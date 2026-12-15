# Issue 03: AIEngine Layer 1 (Pi-Style ProviderGateway & SSEParser) + Layer 3 (WebSearchService)

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: 01

## Scope
- `AIEngine/Models/`: Unified Pi-style provider models (`AIProviderConfig`, `AIModelInfo`, `AIModelCapabilities`, `AIMessage`, `AIContentPart`, `AIToolCallRequest`, `AIToolResultPayload`, `ProviderStreamEvent`, `SearchCitation`, `WebSearchBackend`).
- `AIEngine/Providers/SSEParser.swift`: Zero-dependency incremental SSE line/frame parser handling partial UTF-8 chunks, `\r\n` and `\n`, multi-line `data:` fields, `event:` names, comments, and `[DONE]`.
- `AIEngine/Providers/`:
  - `OpenAICompatibleProvider`: Full OpenAI Chat Completions (`GET /v1/models` parsing LocalProxy `data[].id` & modalities, streaming `delta.reasoning_content` / `delta.reasoning` -> `.reasoningDelta`, `delta.content` -> `.textDelta`, incremental `delta.tool_calls` assembly -> `.toolCall`, Base64 `image_url` multimodal input, `POST /chat/completions` connection test). Covers OpenAI, LocalProxy (`http://127.0.0.1:8000/v1`), DeepSeek, OpenRouter, LM Studio.
  - `AnthropicProvider`: Claude Messages API (`x-api-key`, `anthropic-version: 2023-06-01`, Base64 `image` blocks, `thinking_delta`, `text_delta`, `input_json_delta` / `tool_use` assembly).
  - `GeminiProvider`: Google Generative Language `streamGenerateContent?alt=sse` (`inline_data` images, `thought` parts, text parts, `functionCall`).
  - `OllamaProvider`: `/api/tags` model list + `/api/chat` NDJSON streaming (text, thinking, images, `tool_calls`).
  - `ProviderGateway`: Factory & request dispatcher reading API key from `KeychainStore` (optional for localhost endpoints like LocalProxy/Ollama/LM Studio).
- `AIEngine/Search/WebSearchService.swift`: Unified `WebSearchProviding` with native `URLSession` adapters for Tavily, Perplexity Sonar, Brave Search API, SearXNG, and MCP search tool bridge returning `[SearchCitation]`.

## Testing Seam (TDD)
- `AIEngineTests`:
  - `SSEParser` chunk boundary splitting, CRLF, multi-line `data`, `[DONE]`.
  - `URLProtocol` mocked tests for OpenAI/LocalProxy (reasoning + text + split `tool_calls` + `/v1/models`), Anthropic (`thinking_delta` + `text_delta` + `tool_use`), Gemini SSE, and Ollama NDJSON.
  - `WebSearchService` response parsing & `[1][2]` citation generation for Tavily, Brave, SearXNG, and Perplexity.
