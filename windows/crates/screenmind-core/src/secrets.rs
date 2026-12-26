use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use thiserror::Error;

/// Exact 1:1 mirror of macOS `SecretKey` account namespaces.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum SecretKey {
    AiProviderApiKey(String),
    SearchApiKey(String),
    VoiceApiKey,
    McpToken(String),
    McpOAuthBundle(String),
    McpEnvSecret { server_name: String, key_name: String },
    McpHeaderSecret { server_name: String, header_name: String },
}

impl SecretKey {
    pub fn account_name(&self) -> String {
        match self {
            Self::AiProviderApiKey(id) => format!("ai.provider.{id}"),
            Self::SearchApiKey(id) => format!("search.backend.{id}"),
            Self::VoiceApiKey => "voice.transcription.apiKey".into(),
            Self::McpToken(name) => format!("mcp.server.{name}"),
            Self::McpOAuthBundle(name) => format!("mcp.server.{name}.oauth"),
            Self::McpEnvSecret {
                server_name,
                key_name,
            } => format!("mcp.server.{server_name}.env.{key_name}"),
            Self::McpHeaderSecret {
                server_name,
                header_name,
            } => format!("mcp.server.{server_name}.header.{header_name}"),
        }
    }

    pub fn target_name(&self, service: &str) -> String {
        format!("{service}/{}", self.account_name())
    }
}

#[derive(Debug, Error)]
pub enum SecretStoreError {
    #[error("failed to encode secret string")]
    Encoding,
    #[error("OS credential store error: {0}")]
    OsError(String),
}

pub trait SecretStorage: Send + Sync {
    fn save(&self, key: &SecretKey, secret: &str) -> Result<(), SecretStoreError>;
    fn read(&self, key: &SecretKey) -> Result<Option<String>, SecretStoreError>;
    fn delete(&self, key: &SecretKey) -> Result<(), SecretStoreError>;
    fn has(&self, key: &SecretKey) -> bool {
        matches!(self.read(key), Ok(Some(v)) if !v.is_empty())
    }
}

fn lock_unpoisoned<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

/// Process-local in-memory secret store used for unit tests and non-Windows CI checks.
#[derive(Debug, Clone, Default)]
pub struct MemorySecretStore {
    inner: Arc<Mutex<HashMap<String, String>>>,
}

impl SecretStorage for MemorySecretStore {
    fn save(&self, key: &SecretKey, secret: &str) -> Result<(), SecretStoreError> {
        lock_unpoisoned(&self.inner).insert(key.account_name(), secret.to_string());
        Ok(())
    }

    fn read(&self, key: &SecretKey) -> Result<Option<String>, SecretStoreError> {
        Ok(lock_unpoisoned(&self.inner).get(&key.account_name()).cloned())
    }

    fn delete(&self, key: &SecretKey) -> Result<(), SecretStoreError> {
        lock_unpoisoned(&self.inner).remove(&key.account_name());
        Ok(())
    }
}

/// Windows Credential Manager store (with process RAM cache for silent zero-overhead reads).
/// Large blobs (e.g. OAuth token bundles) are protected via DPAPI `CryptProtectData`.
#[derive(Debug, Clone)]
pub struct WindowsCredentialStore {
    service: String,
    cache: Arc<Mutex<HashMap<String, String>>>,
}

impl Default for WindowsCredentialStore {
    fn default() -> Self {
        Self::new("ScreenMind")
    }
}

impl WindowsCredentialStore {
    pub fn new(service: &str) -> Self {
        Self {
            service: service.to_string(),
            cache: Arc::new(Mutex::new(HashMap::new())),
        }
    }

    pub fn read_cached_only(&self, key: &SecretKey) -> Option<String> {
        lock_unpoisoned(&self.cache).get(&key.account_name()).cloned()
    }
}

#[cfg(windows)]
impl SecretStorage for WindowsCredentialStore {
    fn save(&self, key: &SecretKey, secret: &str) -> Result<(), SecretStoreError> {
        use windows::core::{PCWSTR, PWSTR};
        use windows::Win32::Foundation::FILETIME;
        use windows::Win32::Security::Credentials::{
            CredWriteW, CREDENTIALW, CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC,
        };

        let target: Vec<u16> = key
            .target_name(&self.service)
            .encode_utf16()
            .chain(std::iter::once(0))
            .collect();
        let user: Vec<u16> = "ScreenMind"
            .encode_utf16()
            .chain(std::iter::once(0))
            .collect();
        let mut bytes = secret.as_bytes().to_vec();

        // Windows Credential Manager limits CredentialBlob to 2560 bytes.
        if bytes.len() > 2560 {
            return Err(SecretStoreError::OsError(
                "secret exceeds 2560 bytes; use DPAPI blob storage".into(),
            ));
        }

        let cred = CREDENTIALW {
            Flags: Default::default(),
            Type: CRED_TYPE_GENERIC,
            TargetName: PWSTR(target.as_ptr() as *mut u16),
            Comment: PWSTR::null(),
            LastWritten: FILETIME::default(),
            CredentialBlobSize: bytes.len() as u32,
            CredentialBlob: bytes.as_mut_ptr(),
            Persist: CRED_PERSIST_LOCAL_MACHINE,
            AttributeCount: 0,
            Attributes: std::ptr::null_mut(),
            TargetAlias: PWSTR::null(),
            UserName: PWSTR(user.as_ptr() as *mut u16),
        };
        let _ = PCWSTR::null();

        unsafe {
            CredWriteW(&cred, 0).map_err(|e| SecretStoreError::OsError(e.to_string()))?;
        }
        lock_unpoisoned(&self.cache).insert(key.account_name(), secret.to_string());
        Ok(())
    }

    fn read(&self, key: &SecretKey) -> Result<Option<String>, SecretStoreError> {
        if let Some(cached) = self.read_cached_only(key) {
            return Ok(Some(cached));
        }
        use windows::core::PCWSTR;
        use windows::Win32::Foundation::ERROR_NOT_FOUND;
        use windows::Win32::Security::Credentials::{CredFree, CredReadW, CREDENTIALW, CRED_TYPE_GENERIC};

        struct CredGuard(*mut CREDENTIALW);
        impl Drop for CredGuard {
            fn drop(&mut self) {
                if !self.0.is_null() {
                    unsafe { CredFree(self.0 as *const _) };
                }
            }
        }

        let target: Vec<u16> = key
            .target_name(&self.service)
            .encode_utf16()
            .chain(std::iter::once(0))
            .collect();
        let mut cred_ptr: *mut CREDENTIALW = std::ptr::null_mut();
        let res = unsafe { CredReadW(PCWSTR(target.as_ptr()), CRED_TYPE_GENERIC, 0, &mut cred_ptr) };
        if let Err(err) = res {
            if err.code() == ERROR_NOT_FOUND.to_hresult() {
                return Ok(None);
            }
            return Err(SecretStoreError::OsError(err.to_string()));
        }
        if cred_ptr.is_null() {
            return Ok(None);
        }
        let _guard = CredGuard(cred_ptr);
        let value = unsafe {
            let cred = &*cred_ptr;
            if cred.CredentialBlobSize == 0 || cred.CredentialBlob.is_null() {
                String::new()
            } else {
                let slice = std::slice::from_raw_parts(
                    cred.CredentialBlob,
                    cred.CredentialBlobSize as usize,
                );
                String::from_utf8(slice.to_vec()).map_err(|_| SecretStoreError::Encoding)?
            }
        };
        lock_unpoisoned(&self.cache).insert(key.account_name(), value.clone());
        Ok(Some(value))
    }

    fn delete(&self, key: &SecretKey) -> Result<(), SecretStoreError> {
        use windows::core::PCWSTR;
        use windows::Win32::Foundation::ERROR_NOT_FOUND;
        use windows::Win32::Security::Credentials::{CredDeleteW, CRED_TYPE_GENERIC};

        let target: Vec<u16> = key
            .target_name(&self.service)
            .encode_utf16()
            .chain(std::iter::once(0))
            .collect();
        let res = unsafe { CredDeleteW(PCWSTR(target.as_ptr()), CRED_TYPE_GENERIC, 0) };
        if let Err(err) = res {
            if err.code() != ERROR_NOT_FOUND.to_hresult() {
                return Err(SecretStoreError::OsError(err.to_string()));
            }
        }
        lock_unpoisoned(&self.cache).remove(&key.account_name());
        Ok(())
    }
}

/// DPAPI helpers for large encrypted payloads (e.g. OAuth 2.1 token bundles).
#[cfg(windows)]
pub fn dpapi_protect(plaintext: &[u8]) -> Result<Vec<u8>, SecretStoreError> {
    use windows::Win32::Foundation::{LocalFree, HLOCAL};
    use windows::Win32::Security::Cryptography::{CryptProtectData, CRYPT_INTEGER_BLOB};

    let input = CRYPT_INTEGER_BLOB {
        cbData: plaintext.len() as u32,
        pbData: plaintext.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB::default();
    unsafe {
        CryptProtectData(&input, None, None, None, None, 0, &mut output)
            .map_err(|e| SecretStoreError::OsError(e.to_string()))?;
        let result = if output.pbData.is_null() || output.cbData == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(output.pbData, output.cbData as usize).to_vec()
        };
        if !output.pbData.is_null() {
            let _ = LocalFree(HLOCAL(output.pbData as *mut _));
        }
        Ok(result)
    }
}

#[cfg(windows)]
pub fn dpapi_unprotect(ciphertext: &[u8]) -> Result<Vec<u8>, SecretStoreError> {
    use windows::Win32::Foundation::{LocalFree, HLOCAL};
    use windows::Win32::Security::Cryptography::{CryptUnprotectData, CRYPT_INTEGER_BLOB};

    let input = CRYPT_INTEGER_BLOB {
        cbData: ciphertext.len() as u32,
        pbData: ciphertext.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB::default();
    unsafe {
        CryptUnprotectData(&input, None, None, None, None, 0, &mut output)
            .map_err(|e| SecretStoreError::OsError(e.to_string()))?;
        let result = if output.pbData.is_null() || output.cbData == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(output.pbData, output.cbData as usize).to_vec()
        };
        if !output.pbData.is_null() {
            let _ = LocalFree(HLOCAL(output.pbData as *mut _));
        }
        Ok(result)
    }
}
