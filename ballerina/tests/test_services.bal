// Copyright (c) 2025 WSO2 LLC. (http://www.wso2.org).
//
// WSO2 Inc. licenses this file to you under the Apache License,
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

import ballerina/http;
import ballerina/lang.runtime;
import ballerina/test;

isolated map<json> chatRequestMessages = {};
isolated map<json> capturedRequests = {};
// The token exchange requests received by the mock token endpoint, in order, per test ID.
isolated map<map<json>[]> tokenExchangeRequests = {};

service /llm on new http:Listener(8080) {
    // Mock Workload Identity Federation token endpoint. Each successful exchange returns `access-<n>`, where `n` is
    // the number of exchanges for the test ID. With `failAfter` > 0, exchanges after the first `failAfter` fail.
    // With `failDelay`, a failing exchange responds after that many seconds. A failing exchange returns a 401, or
    // a 503 with `unavailable`.
    resource function post anthropic/oauth/[string testId]/[int expiresIn]/[int failAfter]/token(
            map<json> payload, decimal? failDelay, boolean unavailable = false)
            returns json|http:Unauthorized|http:ServiceUnavailable {
        int count;
        lock {
            map<json>[] requests = tokenExchangeRequests[testId] ?: [];
            requests.push(payload.clone());
            tokenExchangeRequests[testId] = requests;
            count = requests.length();
        }
        if failAfter == -1 || (failAfter > 0 && count > failAfter) {
            if failDelay is decimal {
                runtime:sleep(failDelay);
            }
            if unavailable {
                return <http:ServiceUnavailable>{
                    body: {'type: "error", 'error: {'type: "overloaded_error", message: "Overloaded"}}
                };
            }
            return <http:Unauthorized>{
                body: {'type: "error", 'error: {'type: "authentication_error", message: "Authentication failed"}}
            };
        }
        return {access_token: string `access-${count}`, token_type: "Bearer", expires_in: expiresIn,
            scope: "workspace:inference"};
    }

    // Mock token endpoint at `/oauth/token` under the capture service URL, for the default token URL.
    resource function post anthropic/capture/[string testId]/oauth/token(map<json> payload) returns json {
        int count;
        lock {
            map<json>[] requests = tokenExchangeRequests[testId] ?: [];
            requests.push(payload.clone());
            tokenExchangeRequests[testId] = requests;
            count = requests.length();
        }
        return {access_token: string `access-${count}`, token_type: "Bearer", expires_in: 3600};
    }

    resource function post anthropic/messages(map<json> payload)returns AnthropicApiResponse|error {
        test:assertEquals(payload["model"], CLAUDE_SONNET_4_6);
        test:assertEquals(payload["max_tokens"], 4096);
        test:assertFalse(payload.hasKey("temperature"));

        json[] messages = check payload["messages"].ensureType();
        map<json> message = check messages[0].ensureType();
        json[]? content = check message["content"].ensureType();
        if content is () {
            test:assertFail("Expected content in the payload");
        }

        TextContentPart initialTextContent = check content[0].fromJsonWithType();
        string initialText = initialTextContent.text.toString();
        test:assertEquals(message["role"], "user");
        test:assertEquals(content, getExpectedContentParts(initialText));
        json[]? tools = check payload["tools"].ensureType();
        if tools is () || tools.length() == 0 {
            test:assertFail("No tools in the payload");
        }

        map<json> tool = check tools[0].ensureType();
        map<json>? parameters = check tool["input_schema"].ensureType();
        if parameters is () {
            test:assertFail("No parameters in the expected tool in the test with content: " 
                + content.toJsonString());
        }

        test:assertEquals(parameters, getExpectedParameterSchema(initialText),
                string `Test failed for prompt with initial content, ${initialText}`);
        return getTestServiceResponse(initialText);
    }

    resource function post anthropic/chat/messages(map<json> payload) returns AnthropicApiResponse|error {
        json[] messages = check payload["messages"].ensureType();
        map<json> firstMessage = check messages[0].ensureType();
        string key = firstMessage["content"].toString();
        lock {
            chatRequestMessages[key] = messages.cloneReadOnly();
        }
        return {
            id: "test-id",
            model: CLAUDE_SONNET_4_6,
            'type: "message",
            stop_reason: "tool_use",
            role: "assistant",
            stop_sequence: (),
            usage: {input_tokens: 10, output_tokens: 5},
            content: [{'type: "tool_use", id: "toolu_response", name: "sum", input: {a: 4, b: 5}}]
        };
    }

    resource function post anthropic/capture/[string testId]/messages(map<json> payload,
            @http:Header {name: "anthropic-version"} string apiVersion,
            @http:Header {name: "x-api-key"} string? apiKey,
            @http:Header {name: "authorization"} string? authorization,
            @http:Header {name: "anthropic-workspace-id"} string? workspaceId) returns AnthropicApiResponse|error {
        string model = check payload["model"].ensureType();
        boolean isGenerateRequest = payload.hasKey("tool_choice");
        string method = isGenerateRequest ? "generate" : "chat";
        lock {
            capturedRequests[string `${testId}:${method}`] = payload.cloneReadOnly();
            capturedRequests[string `${testId}:${method}:anthropic-version`] = apiVersion;
            capturedRequests[string `${testId}:${method}:x-api-key`] = apiKey;
            capturedRequests[string `${testId}:${method}:authorization`] = authorization;
            capturedRequests[string `${testId}:${method}:anthropic-workspace-id`] = workspaceId;
        }
        return {
            id: "test-id",
            model,
            'type: "message",
            stop_reason: isGenerateRequest ? "tool_use" : "end_turn",
            role: "assistant",
            stop_sequence: (),
            usage: {input_tokens: 10, output_tokens: 5},
            content: isGenerateRequest
                ? [{'type: "tool_use", id: "toolu_1", name: GET_RESULTS_TOOL, input: {result: 1}}]
                : [{'type: "text", text: "Hello"}]
        };
    }

    resource function post anthropic/truncated/messages() returns AnthropicApiResponse => {
        id: "test-id",
        model: CLAUDE_OPUS_5_5,
        'type: "message",
        stop_reason: "max_tokens",
        role: "assistant",
        stop_sequence: (),
        usage: {input_tokens: 10, output_tokens: 4096},
        content: [{'type: "tool_use", id: "toolu_1", name: GET_RESULTS_TOOL, input: {}}]
    };

    resource function post anthropic/thinking/messages() returns AnthropicApiResponse => {
        id: "test-id",
        model: CLAUDE_OPUS_5_5,
        'type: "message",
        stop_reason: "tool_use",
        role: "assistant",
        stop_sequence: (),
        usage: {input_tokens: 10, output_tokens: 5},
        content: [
            {'type: "thinking", "thinking": "", "signature": "sig"},
            {'type: "text", text: "I'll provide the answer using the getResults tool."},
            {'type: "tool_use", id: "toolu_1", name: GET_RESULTS_TOOL, input: {result: 42}}
        ]
    };

    resource function post anthropic/multipletools/messages() returns AnthropicApiResponse => {
        id: "test-id",
        model: CLAUDE_OPUS_5_5,
        'type: "message",
        stop_reason: "tool_use",
        role: "assistant",
        stop_sequence: (),
        usage: {input_tokens: 10, output_tokens: 5},
        content: [
            {'type: "tool_use", id: "toolu_1", name: GET_RESULTS_TOOL, input: {result: 7}},
            {'type: "tool_use", id: "toolu_2", name: GET_RESULTS_TOOL, input: {result: 8}}
        ]
    };

    resource function post anthropic/invalidargs/messages() returns AnthropicApiResponse => {
        id: "test-id",
        model: CLAUDE_OPUS_5_5,
        'type: "message",
        stop_reason: "tool_use",
        role: "assistant",
        stop_sequence: (),
        usage: {input_tokens: 10, output_tokens: 5},
        content: [{'type: "tool_use", id: "toolu_1", name: GET_RESULTS_TOOL, input: {result: "not a number"}}]
    };

    resource function post anthropic/notool/messages() returns AnthropicApiResponse => {
        id: "test-id",
        model: CLAUDE_OPUS_5_5,
        'type: "message",
        stop_reason: "end_turn",
        role: "assistant",
        stop_sequence: (),
        usage: {input_tokens: 10, output_tokens: 5},
        content: [{'type: "text", text: "The answer is 1."}]
    };

    resource function post anthropic/failing/messages() returns http:NotFound {
        return {
            body: {
                'type: "error",
                'error: {'type: "not_found_error", message: "model: claude-3-7-sonnet-20250219"}
            }
        };
    }

    resource function post anthropic/malformed/messages() returns json => {unexpected: "format"};

    resource function post anthropic/html/messages() returns http:Ok => {
        body: "<html><body>Gateway page</body></html>",
        mediaType: "text/html"
    };
}

// Records the request payload each mock endpoint received, so tests can assert on what the
// provider actually sent. Asserting inside a resource would surface a failure as an opaque
// HTTP 500 instead of a readable test failure.
isolated map<json> capturedPayloads = {};

isolated function capturePayload(string key, json payload) {
    lock {
        capturedPayloads[key] = payload.clone();
    }
}

isolated function getCapturedPayload(string key) returns json {
    lock {
        return (capturedPayloads[key] ?: ()).clone();
    }
}

// Builds an SSE response from a raw event body.
isolated function sseResponse(string body) returns http:Response {
    http:Response res = new;
    res.setHeader("Content-Type", "text/event-stream");
    res.setTextPayload(body);
    return res;
}

service /streamtest on new http:Listener(9090) {
    resource function post anthropic/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("streamtest", payload);

        http:Response res = new;
        res.setHeader("Content-Type", "text/event-stream");
        // A realistic Anthropic stream: message_start (id/model/input tokens), a text block
        // streamed in two text_delta fragments, a tool_use block whose arguments stream as
        // input_json_delta fragments keyed by index, then message_delta (stop reason + output
        // tokens) and message_stop.
        string sseBody =
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_1\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-3-7-sonnet-20250219\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":10,\"output_tokens\":1}}}\n\n" +
            "event: content_block_start\n" +
            "data: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\" world\"}}\n\n" +
            "event: content_block_stop\n" +
            "data: {\"type\":\"content_block_stop\",\"index\":0}\n\n" +
            "event: content_block_start\n" +
            "data: {\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"tool_use\"," +
            "\"id\":\"toolu_1\",\"name\":\"get_weather\",\"input\":{}}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"input_json_delta\"," +
            "\"partial_json\":\"{\\\"city\\\":\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"input_json_delta\"," +
            "\"partial_json\":\"\\\"Paris\\\"}\"}}\n\n" +
            "event: content_block_stop\n" +
            "data: {\"type\":\"content_block_stop\",\"index\":1}\n\n" +
            "event: message_delta\n" +
            "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"tool_use\"},\"usage\":{\"output_tokens\":7}}\n\n" +
            "event: message_stop\n" +
            "data: {\"type\":\"message_stop\"}\n\n";
        res.setTextPayload(sseBody);
        check caller->respond(res);
    }
}

// Captures what each request path sends, so tests can assert that configuration reaches the
// wire identically across `generate`, `chat`, and `chatAsStream`.
service /configtest on new http:Listener(9093) {

    // Non-streaming endpoint shared by `generate` and `chat`.
    resource function post plain/messages(map<json> payload) returns AnthropicApiResponse {
        capturePayload(payload.hasKey("tool_choice") ? "generate" : "chat", payload);
        return {
            id: "msg_cfg",
            'type: "message",
            role: "assistant",
            model: "claude-sonnet-4-5",
            content: [
                {
                    'type: "tool_use",
                    id: "toolu_cfg",
                    name: "getResults",
                    input: {result: "ok"}
                }
            ],
            stop_reason: "tool_use",
            stop_sequence: (),
            usage: {input_tokens: 1, output_tokens: 1}
        };
    }

    // A thinking turn that ends in a tool call: thinking, redacted thinking, then the call.
    resource function post thinkingtool/messages(map<json> payload) returns AnthropicApiResponse {
        capturePayload("thinkingtool", payload);
        return {
            id: "msg_tt",
            'type: "message",
            role: "assistant",
            model: "claude-sonnet-4-5",
            content: [
                {'type: "thinking", thinking: "I need the weather tool.", signature: "sig-chat"},
                {'type: "redacted_thinking", data: "encrypted-chat"},
                {'type: "tool_use", id: "toolu_tt", name: "getWeather", input: {city: "Colombo"}}
            ],
            stop_reason: "tool_use",
            stop_sequence: (),
            usage: {input_tokens: 1, output_tokens: 1}
        };
    }

    // A non-streamed thinking turn whose thinking block has no signature, as a gateway may return it.
    resource function post thinkingunsigned/messages(map<json> payload) returns AnthropicApiResponse {
        capturePayload("thinkingunsigned", payload);
        return {
            id: "msg_tu",
            'type: "message",
            role: "assistant",
            model: "claude-sonnet-4-5",
            content: [
                {'type: "thinking", thinking: "No signature here."},
                {'type: "tool_use", id: "toolu_tu", name: "getWeather", input: {city: "Colombo"}}
            ],
            stop_reason: "tool_use",
            stop_sequence: (),
            usage: {input_tokens: 1, output_tokens: 1}
        };
    }

    // The same thinking turn, streamed: the signature arrives in its own delta.
    resource function post thinkingtoolstream/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("thinkingtoolstream", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_ts\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}}\n\n" +
            "event: content_block_start\n" +
            "data: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"thinking\",\"thinking\":\"\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"I need \"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"the tool.\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"signature_delta\",\"signature\":\"sig-stream\"}}\n\n" +
            "event: content_block_stop\ndata: {\"type\":\"content_block_stop\",\"index\":0}\n\n" +
            "event: content_block_start\n" +
            "data: {\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"tool_use\",\"id\":\"toolu_ts\",\"name\":\"getWeather\",\"input\":{}}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{}\"}}\n\n" +
            "event: content_block_stop\ndata: {\"type\":\"content_block_stop\",\"index\":1}\n\n" +
            "event: message_delta\n" +
            "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"tool_use\"},\"usage\":{\"output_tokens\":5}}\n\n" +
            "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"));
    }

    // Streamed thinking turns that end in tool calls, one per scenario in `thinkingStreamScenarios`.
    resource function post thinkingvariant/[string scenario]/messages(map<json> payload, http:Caller caller)
            returns error? {
        capturePayload("thinkingvariant/" + scenario, payload);
        string body = thinkingStreamScenarios[scenario] ?: "";
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_tv\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}}\n\n" + body +
            "event: message_delta\n" +
            "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"tool_use\"},\"usage\":{\"output_tokens\":5}}\n\n" +
            "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"));
    }

    // Records the `anthropic-beta` header of a streamed request.
    resource function post betaheader/messages(http:Request request, http:Caller caller) returns error? {
        string|http:HeaderNotFoundError beta = request.getHeader("anthropic-beta");
        capturePayload("betaheader", beta is string ? beta : ());
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_b\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}}\n\n" +
            "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"));
    }

    resource function post 'stream/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("chatAsStream", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_c\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}}\n\n" +
            "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"));
    }
}

// Content-block events for `/configtest/thinkingvariant/{scenario}`, between `message_start` and the closing
// `message_delta` (stop reason `tool_use`) and `message_stop`.
final readonly & map<string> thinkingStreamScenarios = {
    // A signed thinking block and a redacted one, then a tool call.
    "redacted": thinkingBlockEvents(0, "Weighing it.", "sig-rd") +
        "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"redacted_thinking\",\"data\":\"encrypted-stream\"}}\n\n" +
        toolUseEvents(2, "toolu_rd", "{}"),
    // A thinking block whose signature never arrives.
    "unsigned": "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"thinking\",\"thinking\":\"\"}}\n\n" +
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"Unsigned.\"}}\n\n" +
        toolUseEvents(1, "toolu_us", "{}"),
    // A signed thinking block next to a redacted one that carries no data.
    "redactednodata": thinkingBlockEvents(0, "Weighing it.", "sig-rn") +
        "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"redacted_thinking\"}}\n\n" +
        toolUseEvents(2, "toolu_rn", "{}"),
    // Thinking and text shift the content-block index of two parallel calls; the first call's arguments
    // arrive in two fragments.
    "parallel": thinkingBlockEvents(0, "Two calls.", "sig-p") +
        "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}\n\n" +
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"Checking.\"}}\n\n" +
        "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":2,\"content_block\":{\"type\":\"tool_use\",\"id\":\"toolu_p1\",\"name\":\"getWeather\",\"input\":{}}}\n\n" +
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{\\\"city\\\": \"}}\n\n" +
        "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":3,\"content_block\":{\"type\":\"tool_use\",\"id\":\"toolu_p2\",\"name\":\"getTime\",\"input\":{}}}\n\n" +
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"\\\"Colombo\\\"}\"}}\n\n" +
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":3,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{}\"}}\n\n"
};

// The events of a signed thinking block at content-block `index`.
isolated function thinkingBlockEvents(int index, string thinking, string signature) returns string =>
    string `event: content_block_start${"\n"}data: {"type":"content_block_start","index":${index},"content_block":{"type":"thinking","thinking":""}}${"\n\n"}` +
    string `event: content_block_delta${"\n"}data: {"type":"content_block_delta","index":${index},"delta":{"type":"thinking_delta","thinking":"${thinking}"}}${"\n\n"}` +
    string `event: content_block_delta${"\n"}data: {"type":"content_block_delta","index":${index},"delta":{"type":"signature_delta","signature":"${signature}"}}${"\n\n"}`;

// The events of a `getWeather` tool call at content-block `index`, with its arguments in one fragment.
isolated function toolUseEvents(int index, string id, string arguments) returns string =>
    string `event: content_block_start${"\n"}data: {"type":"content_block_start","index":${index},"content_block":{"type":"tool_use","id":"${id}","name":"getWeather","input":{}}}${"\n\n"}` +
    string `event: content_block_delta${"\n"}data: {"type":"content_block_delta","index":${index},"delta":{"type":"input_json_delta","partial_json":${arguments.toJsonString()}}}${"\n\n"}`;

// Streams that fail after the transport has already reported success. Each one models a way
// a generation can break mid-flight without the HTTP layer noticing.
service /streamedge on new http:Listener(9092) {

    // Generation fails partway through with an Anthropic `error` event.
    resource function post errorevent/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("errorevent", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_e\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":5,\"output_tokens\":1}}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0," +
            "\"delta\":{\"type\":\"text_delta\",\"text\":\"Partial\"}}\n\n" +
            "event: error\n" +
            "data: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\"," +
            "\"message\":\"Overloaded\"}}\n\n"));
    }

    // Connection drops mid-generation: content arrives, `message_stop` never does.
    resource function post truncated/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("truncated", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_t\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":5,\"output_tokens\":1}}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0," +
            "\"delta\":{\"type\":\"text_delta\",\"text\":\"Partial\"}}\n\n"));
    }

    // Streams that look complete but carry a malformed lifecycle or content event: each must
    // fail the stream rather than end it as a success.
    resource function post invalid/[string scenario]/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("invalid/" + scenario, payload);
        string 'start = "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_i\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":5,\"output_tokens\":1}}}\n\n";
        string text = "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0," +
            "\"delta\":{\"type\":\"text_delta\",\"text\":\"Hi\"}}\n\n";
        string stop = "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n";
        string body = invalidStreamScenarios[scenario] ?: "";
        check caller->respond(sseResponse(
            re `\{START\}`.replaceAll(re `\{TEXT\}`.replaceAll(re `\{STOP\}`.replaceAll(body, stop), text), 'start)));
    }

    // The request is rejected before the stream starts.
    resource function post badrequest/messages(map<json> payload) returns http:BadRequest {
        return {body: {'type: "error", 'error: {'type: "invalid_request_error", message: "max_tokens: field required"}}};
    }

    // A chunk whose `data` is not valid JSON.
    resource function post malformed/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("malformed", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_m\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":5,\"output_tokens\":1}}}\n\n" +
            "event: content_block_delta\n" +
            "data: {not-json\n\n"));
    }

    // An `error` event whose `data` is plain text rather than JSON, as a gateway or proxy
    // in front of the API may send.
    resource function post plaintexterror/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("plaintexterror", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_e\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":5,\"output_tokens\":1}}}\n\n" +
            "event: error\n" +
            "data: upstream connect error or disconnect/reset before headers\n\n"));
    }

    // A well-formed stream carrying a `cache_creation` object with only one of its two
    // TTL buckets - the shape that used to wipe out every chunk's id and the prompt tokens.
    resource function post partialusage/messages(map<json> payload, http:Caller caller) returns error? {
        capturePayload("partialusage", payload);
        check caller->respond(sseResponse(
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_p\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-sonnet-4-5\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":9,\"output_tokens\":1," +
            "\"cache_creation\":{\"ephemeral_5m_input_tokens\":4}}}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0," +
            "\"delta\":{\"type\":\"text_delta\",\"text\":\"Hi\"}}\n\n" +
            "event: message_delta\n" +
            "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"}," +
            "\"usage\":{\"output_tokens\":3}}\n\n" +
            "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"));
    }
}

service /streamtest on new http:Listener(9091) {
    resource function post anthropic/messages(map<json> payload, http:Caller caller) returns error? {
        test:assertTrue(payload.hasKey("stream"), "stream flag must be set");
        test:assertEquals(payload["stream"], true);

        http:Response res = new;
        res.setHeader("Content-Type", "text/event-stream");
        // A text-only Anthropic stream: no tool calls, and a natural `end_turn` stop reason
        // (normalizes to `ai:STOP`) rather than `tool_use`.
        string sseBody =
            "event: message_start\n" +
            "data: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_2\",\"type\":\"message\"," +
            "\"role\":\"assistant\",\"model\":\"claude-3-7-sonnet-20250219\",\"content\":[]," +
            "\"usage\":{\"input_tokens\":8,\"output_tokens\":1}}}\n\n" +
            "event: content_block_start\n" +
            "data: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello\"}}\n\n" +
            "event: content_block_delta\n" +
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\" world\"}}\n\n" +
            "event: content_block_stop\n" +
            "data: {\"type\":\"content_block_stop\",\"index\":0}\n\n" +
            "event: message_delta\n" +
            "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"},\"usage\":{\"output_tokens\":2}}\n\n" +
            "event: message_stop\n" +
            "data: {\"type\":\"message_stop\"}\n\n";
        res.setTextPayload(sseBody);
        check caller->respond(res);
    }
}

// Bodies for `/streamedge/invalid/{scenario}`: `{START}`, `{TEXT}` and `{STOP}` stand for a valid
// `message_start`, text delta and `message_stop`.
final readonly & map<string> invalidStreamScenarios = {
    "stopnotjson": "{START}{TEXT}event: message_stop\ndata: {not-json\n\n",
    "stopnotrecord": "{START}{TEXT}event: message_stop\ndata: \"done\"\n\n",
    "startmalformed": "event: message_start\ndata: {\"type\":\"message_start\",\"message\":\"msg\"}\n\n{TEXT}{STOP}",
    "textmissing": "{START}event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\"}}\n\n{STOP}",
    "thinkingmissing": "{START}event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\"}}\n\n{STOP}",
    "partialjsonmissing": "{START}event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"input_json_delta\"}}\n\n{STOP}",
    "tooluseidmissing": "{START}event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"tool_use\",\"name\":\"getWeather\",\"input\":{}}}\n\n{STOP}",
    "toolusenamemissing": "{START}event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"tool_use\",\"id\":\"toolu_1\",\"input\":{}}}\n\n{STOP}",
    // Not invalid, but served the same way: an `error` event without data, and stops for `max_tokens` and `pause_turn`.
    "errornodata": "{START}{TEXT}event: error\n\n{STOP}",
    "maxtokens": "{START}{TEXT}event: message_delta\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"max_tokens\"},\"usage\":{\"output_tokens\":1}}\n\n{STOP}",
    "pauseturn": "{START}{TEXT}event: message_delta\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"pause_turn\"},\"usage\":{\"output_tokens\":1}}\n\n{STOP}"
};
