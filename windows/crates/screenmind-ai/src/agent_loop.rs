//! Pi-style AgentLoop combining inline `<tool_call>` parsing (Qwen3 XML / Hermes JSON)
//! and MCP write-confirmation gating (`PendingApproval` for mutating tools).

use crate::extract_inline_tool_calls;
use crate::mcp::requires_write_confirmation;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolMetadata {
    pub name: String,
    pub read_only_hint: Option<bool>,
    pub destructive_hint: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AgentStepOutcome {
    FinalAnswer {
        text: String,
    },
    AutoExecuteTools {
        assistant_text: String,
        calls: Vec<(String, String)>,
    },
    PendingApproval {
        assistant_text: String,
        tool_name: String,
        arguments_json: String,
    },
}

/// Evaluates one assistant completion chunk: extracts inline `<tool_call>` tags,
/// checks the write-safety gate, and returns the next deterministic state transition.
pub fn evaluate_agent_turn(
    raw_assistant_output: &str,
    confirm_before_write: bool,
    tool_catalog: &[ToolMetadata],
) -> AgentStepOutcome {
    let (cleaned, calls) = extract_inline_tool_calls(raw_assistant_output);
    if calls.is_empty() {
        return AgentStepOutcome::FinalAnswer { text: cleaned };
    }
    for call in &calls {
        let meta = tool_catalog.iter().find(|t| t.name == call.name);
        let ro = meta.and_then(|m| m.read_only_hint);
        let desc = meta.and_then(|m| m.destructive_hint);
        if requires_write_confirmation(&call.name, confirm_before_write, ro, desc) {
            return AgentStepOutcome::PendingApproval {
                assistant_text: cleaned,
                tool_name: call.name.clone(),
                arguments_json: call.arguments_json.clone(),
            };
        }
    }
    AgentStepOutcome::AutoExecuteTools {
        assistant_text: cleaned,
        calls: calls
            .into_iter()
            .map(|c| (c.name, c.arguments_json))
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn agent_loop_auto_executes_read_tool_and_gates_mutating_tool() {
        let catalog = vec![
            ToolMetadata {
                name: "search_docs".into(),
                read_only_hint: Some(true),
                destructive_hint: Some(false),
            },
            ToolMetadata {
                name: "delete_record".into(),
                read_only_hint: Some(false),
                destructive_hint: Some(true),
            },
        ];

        let read_out = r#"<tool_call>{"name":"search_docs","arguments":{"q":"rust"}}</tool_call>"#;
        match evaluate_agent_turn(read_out, true, &catalog) {
            AgentStepOutcome::AutoExecuteTools { calls, .. } => {
                assert_eq!(calls.len(), 1);
                assert_eq!(calls[0].0, "search_docs");
            }
            other => panic!("expected AutoExecuteTools, got {other:?}"),
        }

        let write_out = r#"Deleting now.<tool_call><function=delete_record><parameter=id>42</parameter></function></tool_call>"#;
        match evaluate_agent_turn(write_out, true, &catalog) {
            AgentStepOutcome::PendingApproval {
                tool_name,
                arguments_json,
                ..
            } => {
                assert_eq!(tool_name, "delete_record");
                assert!(arguments_json.contains("42"));
            }
            other => panic!("expected PendingApproval, got {other:?}"),
        }

        match evaluate_agent_turn("Plain reply", true, &catalog) {
            AgentStepOutcome::FinalAnswer { text } => assert_eq!(text, "Plain reply"),
            other => panic!("expected FinalAnswer, got {other:?}"),
        }
    }
}
