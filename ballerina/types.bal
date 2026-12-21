// Copyright (c) 2025 WSO2 LLC (http://www.wso2.com).
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.

import ballerina/ai;
import ballerina/http;

# Configurations for controlling the behaviours when communicating with a remote HTTP endpoint.
@display {label: "Connection Configuration"}
public type ConnectionConfig record {|

    # The HTTP version understood by the client
    @display {label: "HTTP Version"}
    http:HttpVersion httpVersion = http:HTTP_2_0;

    # Configurations related to HTTP/1.x protocol
    @display {label: "HTTP1 Settings"}
    http:ClientHttp1Settings http1Settings?;

    # Configurations related to HTTP/2 protocol
    @display {label: "HTTP2 Settings"}
    http:ClientHttp2Settings http2Settings?;

    # The maximum time to wait (in seconds) for a response before closing the connection
    @display {label: "Timeout"}
    decimal timeout = 60;

    # The choice of setting `forwarded`/`x-forwarded` header
    @display {label: "Forwarded"}
    string forwarded = "disable";

    # Configurations associated with request pooling
    @display {label: "Pool Configuration"}
    http:PoolConfiguration poolConfig?;

    # HTTP caching related configurations
    @display {label: "Cache Configuration"}
    http:CacheConfig cache?;

    # Specifies the way of handling compression (`accept-encoding`) header
    @display {label: "Compression"}
    http:Compression compression = http:COMPRESSION_AUTO;

    # Configurations associated with the behaviour of the Circuit Breaker
    @display {label: "Circuit Breaker Configuration"}
    http:CircuitBreakerConfig circuitBreaker?;

    # Configurations associated with retrying
    @display {label: "Retry Configuration"}
    http:RetryConfig retryConfig?;

    # Configurations associated with inbound response size limits
    @display {label: "Response Limit Configuration"}
    http:ResponseLimitConfigs responseLimits?;

    # SSL/TLS-related options
    @display {label: "Secure Socket Configuration"}
    http:ClientSecureSocket secureSocket?;

    # Proxy server related options
    @display {label: "Proxy Configuration"}
    http:ProxyConfig proxy?;

    # Enables the inbound payload validation functionality which provided by the constraint package. Enabled by default
    @display {label: "Payload Validation"}
    boolean validation = true;
|};

# Models types for Anthropic
@display {label: "Anthropic Model Names"}
public enum ANTHROPIC_MODEL_NAMES {
    # # Deprecated
    # Deprecated by Anthropic, retiring on November 30, 2026.
    # See https://platform.claude.com/docs/en/about-claude/model-deprecations
    @deprecated
    CLAUDE_SONNET_4_5 = "claude-sonnet-4-5",
    # # Deprecated
    # Deprecated by Anthropic, retiring on November 30, 2026.
    # See https://platform.claude.com/docs/en/about-claude/model-deprecations
    @deprecated
    CLAUDE_SONNET_4_5_20250929 = "claude-sonnet-4-5-20250929",
    CLAUDE_HAIKU_4_5 = "claude-haiku-4-5",
    CLAUDE_HAIKU_4_5_20251001 = "claude-haiku-4-5-20251001",
    CLAUDE_OPUS_4_5 = "claude-opus-4-5",
    CLAUDE_OPUS_4_5_20251101 = "claude-opus-4-5-20251101",
    CLAUDE_OPUS_4_6 = "claude-opus-4-6",
    CLAUDE_OPUS_4_7 = "claude-opus-4-7",
    CLAUDE_OPUS_4_8 = "claude-opus-4-8",
    CLAUDE_SONNET_4_6 = "claude-sonnet-4-6",
    CLAUDE_HAIKU_5_5 = "claude-haiku-5-5",
    CLAUDE_SONNET_5 = "claude-sonnet-5",
    CLAUDE_SONNET_5_5 = "claude-sonnet-5-5",
    CLAUDE_OPUS_5 = "claude-opus-5",
    CLAUDE_OPUS_5_5 = "claude-opus-5-5",
    CLAUDE_FABLE_5 = "claude-fable-5",
    CLAUDE_FABLE_5_1 = "claude-fable-5-1"
}

# Anthropic API versions, sent in the `anthropic-version` request header.
# See https://platform.claude.com/docs/en/api/versioning
@display {label: "Anthropic API Version"}
public enum ANTHROPIC_API_VERSIONS {
    # The long-standing API version. The default.
    API_VERSION_2023_06_01 = "2023-06-01",
    # Rejects `temperature` on every model, so the connector does not send it on this version.
    # See https://platform.claude.com/docs/en/api/migration-2026-10-21
    API_VERSION_2026_10_21 = "2026-10-21"
}

# Extended thinking (reasoning) configuration for Anthropic models. Exactly one of the
# three variants is chosen; the `type` field discriminates them.
#
# Only Claude 3.7 Sonnet and Claude 4.x models support extended thinking. When thinking is
# `enabled` or `adaptive`, Anthropic requires the default temperature, so the provider
# omits `temperature` from the request in those cases.
@display {label: "Thinking Configuration"}
public type ThinkingConfig EnabledThinking|AdaptiveThinking|DisabledThinking;

# Enables extended thinking with a fixed token budget.
public type EnabledThinking record {|
    # Discriminator; always "enabled"
    "enabled" 'type = "enabled";
    # Maximum number of tokens the model may spend on internal thinking. Must be at least
    # 1024 and strictly less than the request's `maxTokens`.
    int budget_tokens;
|};

# Enables adaptive extended thinking, letting the model decide how much to think.
public type AdaptiveThinking record {|
    # Discriminator; always "adaptive"
    "adaptive" 'type = "adaptive";
    # How the thinking is returned: "summarized" (a condensed summary of the reasoning) or
    # "omitted" (the reasoning is not returned). When absent, the API default applies.
    "summarized"|"omitted" display?;
|};

# Explicitly disables extended thinking (the default behaviour when no config is given).
public type DisabledThinking record {|
    # Discriminator; always "disabled"
    "disabled" 'type = "disabled";
|};

# Anthropic API request message format
type AnthropicMessage record {|
    # Role of the participant in the conversation (e.g., "user" or "assistant")
    string role;
    # The message content, either plain text or a list of content blocks
    string|MessageContentPart[] content;
|};

# Content block in an Anthropic API request message
type MessageContentPart TextContentPart|ToolUseContentPart|ToolResultContentPart|ThinkingContentPart|RedactedThinkingContentPart;

# A thinking block, sent back unchanged in front of the tool calls it led to
type ThinkingContentPart record {|
    # The type of content
    readonly string 'type = "thinking";
    # The model's reasoning
    string thinking;
    # The signature Anthropic checks to accept the block back
    string signature;
|};

# A thinking block whose reasoning Anthropic has encrypted, sent back unchanged
type RedactedThinkingContentPart record {|
    # The type of content
    readonly string 'type = "redacted_thinking";
    # The encrypted reasoning
    string data;
|};

# A thinking or redacted thinking block
type ThinkingPart ThinkingContentPart|RedactedThinkingContentPart;

# Tool use content block representing a tool call made by the model
type ToolUseContentPart record {|
    # The type of content
    readonly string 'type = "tool_use";
    # Unique identifier of the tool use
    string id;
    # Name of the tool being used
    string name;
    # Input parameters for the tool
    map<json> input;
|};

# Tool result content block containing the output of a tool call
type ToolResultContentPart record {|
    # The type of content
    readonly string 'type = "tool_result";
    # Identifier of the tool use this result corresponds to
    string tool_use_id;
    # Output of the tool
    string content;
|};

# Anthropic API response format
type AnthropicApiResponse record {
    # Unique identifier for the response message
    string id;
    # The Anthropic model used for generating the response
    string model;
    # The type of the response (e.g., "message")
    string 'type;
    # Array of content blocks containing the response text and media
    ContentBlock[] content;
    # Role of the message sender (typically "assistant")
    string role;
    # Reason why the generation stopped (e.g., "end_turn", "max_tokens")
    string stop_reason;
    # The sequence that caused generation to stop, if applicable
    string? stop_sequence;
    # Token usage statistics for the request and response
    Usage usage;
};

# Information about what invoked a tool (the model directly or a server-side tool)
type ToolCaller record {
    # Caller type ("direct", "code_execution_20250825", "code_execution_20260120")
    string 'type;
    # Identifier of the server-side tool that invoked this tool, if applicable
    string? tool_id = ();
};

# Content block in Anthropic API response
#
# A single open record covering every content block type returned in the response
# `content` array, discriminated by the `type` field. Each field below is populated
# only for the block type(s) noted.
type ContentBlock record {
    # The type of content. One of: "text", "thinking", "redacted_thinking",
    # "tool_use", "server_tool_use", "web_search_tool_result",
    # "web_fetch_tool_result", "code_execution_tool_result",
    # "bash_code_execution_tool_result", "text_editor_code_execution_tool_result",
    # "tool_search_tool_result", "container_upload"
    string 'type;
    # The actual text content (for text type)
    string text?;
    # Citations supporting the text block (for text type)
    json citations?;
    # Internal reasoning text produced by the model (for thinking type)
    string thinking?;
    # Signature verifying the thinking block integrity (for thinking type)
    string signature?;
    # Opaque data for a redacted thinking block (for redacted_thinking type)
    string data?;
    # Unique identifier for tool_use and server_tool_use blocks
    string id?;
    # Name of the tool being used (for tool_use and server_tool_use types)
    string name?;
    # Input parameters for the tool (for tool_use and server_tool_use types)
    json input?;
    # Information about what invoked the tool (for tool_use, server_tool_use,
    # and tool result types)
    ToolCaller caller?;
    # Identifier of the tool_use block this result corresponds to (for all
    # *_tool_result types)
    string tool_use_id?;
    # The result payload of a server-side tool call (for all *_tool_result types)
    json content?;
    # Identifier of a file uploaded to the container (for container_upload type)
    string file_id?;
};

# Breakdown of cached tokens by TTL bucket.
#
# Every field is optional: these are wire-format records, and Anthropic may omit a
# bucket or add new ones. A required field here would fail the conversion of the whole
# enclosing response/event, so absence is modelled rather than rejected.
type CacheCreation record {
    # Number of input tokens used to create the 1 hour cache entry, if reported
    int? ephemeral_1h_input_tokens = ();
    # Number of input tokens used to create the 5 minute cache entry, if reported
    int? ephemeral_5m_input_tokens = ();
};

# Breakdown of output tokens by category
type OutputTokensDetails record {
    # Number of output tokens spent on internal reasoning, if reported
    int? thinking_tokens = ();
};

# Number of server-side tool requests made during the response
type ServerToolUsage record {
    # Number of web fetch tool requests, if any were made
    int? web_fetch_requests = ();
    # Number of web search tool requests, if any were made
    int? web_search_requests = ();
};

# Usage statistics in Anthropic API response
type Usage record {
    # Number of tokens in the input messages
    int input_tokens;
    # Number of tokens in the generated response
    int output_tokens;
    # Number of input tokens used for cache creation, if applicable
    int? cache_creation_input_tokens = ();
    # Number of input tokens read from cache, if applicable
    int? cache_read_input_tokens = ();
    # Breakdown of cached tokens by TTL bucket, if applicable
    CacheCreation? cache_creation = ();
    # Geographic region where inference was performed, if applicable
    string? inference_geo = ();
    # Breakdown of output tokens by category, if applicable
    OutputTokensDetails? output_tokens_details = ();
    # Number of server tool requests made during the response, if applicable
    ServerToolUsage? server_tool_use = ();
    # Service tier used for this request (e.g., "standard", "priority", "batch")
    string? service_tier = ();
};

# Anthropic Tool definition
type AnthropicTool record {|
    # Name of the tool
    string name;
    # Description of the tool
    string description;
    # Input schema of the tool in JSON Schema format
    json input_schema;
|};

# Streaming event that initiates the stream with message metadata and input token usage
type StreamMessageStart record {
    # Event type ("message_start")
    string 'type;
    # The initial message object containing metadata and token usage
    StreamMessageStartMessage message;
};

# Container used for code execution tool requests
type MessageContainer record {
    # Unique identifier for the container, if reported
    string? id = ();
    # Expiry timestamp of the container (ISO 8601), if reported
    string? expires_at = ();
};

# Structured information about a model refusal
type RefusalStopDetails record {
    # Event type, always "refusal"
    string 'type;
    # Policy category that triggered the refusal (e.g., "cyber", "bio")
    string? category = ();
    # Human-readable explanation of the refusal, if available
    string? explanation = ();
};

# Message metadata delivered in the message_start streaming event
type StreamMessageStartMessage record {
    # Unique identifier for the message
    string id;
    # Type of the object (always "message")
    string 'type;
    # Role of the message sender (always "assistant")
    string role;
    # The Anthropic model used for generating the response
    string model;
    # Content blocks generated so far, empty array at stream start
    ContentBlock[] content;
    # Reason why generation stopped, null at stream start
    string? stop_reason = ();
    # The sequence that caused generation to stop, null at stream start
    string? stop_sequence = ();
    # Structured refusal details, null unless stop_reason is "refusal"
    RefusalStopDetails? stop_details = ();
    # Container used for code execution requests, if applicable
    MessageContainer? container = ();
    # Token usage statistics at the start of the stream
    Usage usage;
};

# Streaming event marking the beginning of a new content block
type StreamContentBlockStart record {
    # Event type ("content_block_start")
    string 'type;
    # Index of the content block
    int index;
    # The starting content block, in its initial (empty) form. This is the same
    # shape as a response `ContentBlock`; fields like `input`, `text`, and
    # `thinking` start empty and are filled in by subsequent content_block_delta
    # events. Server-side tool results (e.g. web_search_tool_result) arrive here
    # fully populated.
    ContentBlock content_block;
};

# Delta content in a streaming response
#
# A single open record covering every delta variant in a content_block_delta
# event, discriminated by the `type` field. Each field below is populated only
# for the delta type noted.
type StreamDelta record {
    # Type of delta. One of: "text_delta", "input_json_delta", "thinking_delta",
    # "signature_delta", "citations_delta"
    string 'type;
    # Text content chunk (for text_delta type)
    string text?;
    # Partial JSON string chunk of tool input (for input_json_delta type)
    string partial_json?;
    # Reasoning text chunk (for thinking_delta type)
    string thinking?;
    # Signature verifying the thinking block, sent just before content_block_stop
    # (for signature_delta type)
    string signature?;
    # A single citation appended to the text block (for citations_delta type)
    json citation?;
};

# Streaming event that delivers an incremental chunk of content
type StreamContentBlockDelta record {
    # Event type ("content_block_delta")
    string 'type;
    # Index of the content block being updated
    int index;
    # The incremental delta content
    StreamDelta delta;
};

# Streaming event marking the end of a content block
type StreamContentBlockStop record {
    # Event type ("content_block_stop")
    string 'type;
    # Index of the content block that has ended
    int index;
};

# Top-level delta in the message_delta event carrying final message changes
type StreamMessageDeltaData record {
    # Reason why generation stopped (e.g., "end_turn", "tool_use", "refusal")
    string? stop_reason = ();
    # The sequence that caused generation to stop, if applicable
    string? stop_sequence = ();
    # Container used for code execution requests, if applicable
    MessageContainer? container = ();
    # Structured refusal details, set when stop_reason is "refusal"
    RefusalStopDetails? stop_details = ();
};

# Cumulative billing and rate-limit usage reported in the message_delta event.
# This is a subset of the full response `Usage` (no cache_creation breakdown,
# inference_geo, or output_tokens_details).
type MessageDeltaUsage record {
    # Cumulative number of output tokens generated
    int output_tokens;
    # Number of input tokens used, if reported
    int? input_tokens = ();
    # Number of input tokens used for cache creation, if applicable
    int? cache_creation_input_tokens = ();
    # Number of input tokens read from cache, if applicable
    int? cache_read_input_tokens = ();
    # Number of server tool requests made during the response, if applicable
    ServerToolUsage? server_tool_use = ();
    # Service tier used for this request (e.g., "standard", "priority", "batch")
    string? service_tier = ();
};

# Streaming event carrying top-level message changes and cumulative token usage
type StreamMessageDelta record {
    # Event type ("message_delta")
    string 'type;
    # Top-level changes to the final message (stop reason, refusal, container)
    StreamMessageDeltaData delta;
    # Cumulative token usage at the end of the stream
    MessageDeltaUsage usage;
};

# Streaming event that terminates the stream; no further events will follow
type StreamMessageStop record {
    # Event type ("message_stop")
    string 'type;
};

# Body of an `error` streaming event.
#
# Anthropic can fail a request *after* the stream has opened and some content has already
# been delivered (for example `overloaded_error` during generation). The transport still
# reports success, so this event is the only signal that the response is incomplete.
type StreamErrorDetail record {
    # Error category (e.g. "overloaded_error", "api_error", "invalid_request_error")
    string? 'type = ();
    # Human-readable description of the failure
    string? message = ();
};

# Streaming event signalling that generation failed mid-stream
type StreamError record {
    # Event type ("error")
    string 'type;
    # The error reported by the API
    StreamErrorDetail? 'error = ();
};

# Periodic keepalive event sent by the server to maintain the connection
type StreamPing record {
    # Event type ("ping")
    string 'type;
};

# Maps a single Anthropic streaming SSE event onto a normalized `ai:ChatMessageChunk`.
#
# Anthropic's stream is stateful: the message id arrives once on `message_start`, tool
# ids/names arrive on `content_block_start`, and the argument fragments arrive on
# subsequent `content_block_delta` events keyed by the content-block `index`. The caller
# (the iterator) carries that id and passes it in here. Events that carry nothing for the
# caller (`ping`, `content_block_stop`, `message_start`, an unrecognized finish reason) yield
# `()`; malformed payloads yield an `error` so the caller can fail the stream.
#
# + event - The SSE event type (e.g. "content_block_start", "content_block_delta")
# + data - The raw JSON payload of the event
# + id - The message id captured from `message_start`, if known
# + return - The mapped chunk, `()` for non-emitting events, or an error on a malformed payload
isolated function toAiChunk(string event, json data, string? id) returns ai:ChatMessageChunk?|error {
    match event {
        "content_block_start" => {
            StreamContentBlockStart blockStart = check data.cloneWithType();
            ContentBlock block = blockStart.content_block;
            if block.'type != "tool_use" {
                return ();
            }
            // A tool call cannot be completed without its id and name, which only this event carries.
            string? toolId = block.id;
            string? name = block.name;
            if toolId is () || name is () {
                return error("a 'tool_use' block must carry an 'id' and a 'name'");
            }
            return buildChunk(id, toolCalls = [{index: blockStart.index, id: toolId, name}]);
        }
        "content_block_delta" => {
            StreamContentBlockDelta blockDelta = check data.cloneWithType();
            StreamDelta streamDelta = blockDelta.delta;
            match streamDelta.'type {
                "text_delta" => {
                    return buildChunk(id, content = check requiredDeltaField(streamDelta.text, "text_delta", "text"));
                }
                "thinking_delta" => {
                    return buildChunk(id, reasoning = check requiredDeltaField(streamDelta.thinking, "thinking_delta", "thinking"));
                }
                "input_json_delta" => {
                    ai:ToolCallChunk toolCall = {
                        index: blockDelta.index,
                        arguments: check requiredDeltaField(streamDelta.partial_json, "input_json_delta", "partial_json")
                    };
                    return buildChunk(id, toolCalls = [toolCall]);
                }
            }
            return ();
        }
        "message_delta" => {
            StreamMessageDelta messageDelta = check data.cloneWithType();
            ai:FinishReason? finishReason = mapFinishReason(messageDelta.delta.stop_reason);
            if finishReason is () {
                return ();
            }
            return buildChunk(id, finishReason = finishReason);
        }
    }
    return ();
}

# Returns a delta's required field. `StreamDelta` keeps each field optional because it covers every
# delta type, so the field the selected type needs is checked here.
#
# + value - The field's value
# + deltaType - The delta type that requires it
# + fieldName - The field's name
# + return - The value, or an error when the delta does not carry it
isolated function requiredDeltaField(string? value, string deltaType, string fieldName) returns string|error {
    if value is () {
        return error(string `a '${deltaType}' delta must carry '${fieldName}'`);
    }
    return value;
}

# Builds an `ai:ChatMessageChunk`, stamping the carried message id when present. `role` is
# always `ai:ASSISTANT`, as required on every chunk.
#
# + id - The message id, if known
# + content - The answer text fragment, if any
# + reasoning - The reasoning/thinking fragment, if any
# + toolCalls - The incremental tool calls, if any
# + finishReason - The reason the model stopped, if this is the final chunk
# + return - The assembled chunk
isolated function buildChunk(string? id, string? content = (), string? reasoning = (),
        ai:ToolCallChunk[]? toolCalls = (), ai:FinishReason? finishReason = ()) returns ai:ChatMessageChunk {
    ai:ChatMessageChunk chunk = {role: ai:ASSISTANT, content, reasoning, toolCalls, finishReason};
    if id is string {
        chunk.id = id;
    }
    return chunk;
}

# Safely maps an Anthropic `stop_reason` onto the `ai:FinishReason` enum. The `ai` enum is
# the OpenAI set, so Anthropic-specific reasons are folded: `stop_sequence` joins `end_turn`
# as `stop`, `model_context_window_exceeded` joins `max_tokens` as `length`, and `refusal`
# maps to `content_filter`. Any other reason (e.g. `pause_turn`) maps to `other`, so the final
# chunk still reaches the caller; the raw value is recorded on the span. Returns `()` when absent.
#
# + stopReason - The stop reason from the wire `message_delta`
# + return - The mapped `ai:FinishReason`, or `()` when absent
isolated function mapFinishReason(string? stopReason) returns ai:FinishReason? {
    match stopReason {
        "end_turn"|"stop_sequence" => {
            return ai:STOP;
        }
        "max_tokens"|"model_context_window_exceeded" => {
            return ai:LENGTH;
        }
        "tool_use" => {
            return ai:TOOL_CALLS;
        }
        "refusal" => {
            return ai:CONTENT_FILTER;
        }
        () => {
            return ();
        }
    }
    return ai:OTHER;
}

