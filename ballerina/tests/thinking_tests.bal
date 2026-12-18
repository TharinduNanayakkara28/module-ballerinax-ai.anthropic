// Copyright (c) 2026 WSO2 LLC. (http://www.wso2.org).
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
import ballerina/test;

function toolResultHistory(string toolCallId, ai:ChatAssistantMessage assistant) returns ai:ChatMessage[] => [
    {role: ai:USER, content: "Weather in Colombo?"},
    assistant,
    {role: "function", name: "getWeather", id: toolCallId, content: "31C and sunny"}
];

// The assistant turn of the request at `key`, as sent to Anthropic.
function sentAssistantContent(string key) returns json[]|error {
    json payload = getCapturedPayload(key);
    json[] messages = check (check payload.messages).ensureType();
    return (check messages[1].content).ensureType();
}

// With thinking on, Anthropic rejects a tool-use turn sent back without its signed thinking blocks,
// so they are replayed, unchanged and first, in front of the tool call.
@test:Config
function testChatReplaysThinkingBlocksWithTheirToolCall() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtool",
        maxTokens = 4096, thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
    ai:ChatAssistantMessage assistant = check model->chat([{role: ai:USER, content: "Weather in Colombo?"}]);
    _ = check model->chat(toolResultHistory("toolu_tt", assistant));

    json[] content = check sentAssistantContent("thinkingtool");
    test:assertEquals(content[0], {'type: "thinking", thinking: "I need the weather tool.", signature: "sig-chat"});
    test:assertEquals(content[1], {'type: "redacted_thinking", data: "encrypted-chat"});
    test:assertEquals(check content[2].'type, "tool_use");
}

@test:Config
function testChatAsStreamReplaysThinkingBlocksWithTheirToolCall() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtoolstream",
        maxTokens = 4096, thinkingConfig = <AdaptiveThinking>{});
    stream<ai:ChatMessageChunk, ai:Error?> first = check model->chatAsStream([{role: ai:USER, content: "Weather in Colombo?"}]);
    check from ai:ChatMessageChunk _ in first
        do {
        };
    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_ts", arguments: {}}]};
    stream<ai:ChatMessageChunk, ai:Error?> second = check model->chatAsStream(toolResultHistory("toolu_ts", assistant));
    check from ai:ChatMessageChunk _ in second
        do {
        };

    json[] content = check sentAssistantContent("thinkingtoolstream");
    test:assertEquals(content[0], {'type: "thinking", thinking: "I need the tool.", signature: "sig-stream"});
    test:assertEquals(check content[1].'type, "tool_use");
}

// A tool call made without thinking is replayed as before: no thinking block is invented.
@test:Config
function testToolCallWithoutThinkingIsReplayedUnchanged() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtool");
    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_none", arguments: {}}]};
    _ = check model->chat(toolResultHistory("toolu_none", assistant));

    json[] content = check sentAssistantContent("thinkingtool");
    test:assertEquals(content.length(), 1);
    test:assertEquals(check content[0].'type, "tool_use");
}
