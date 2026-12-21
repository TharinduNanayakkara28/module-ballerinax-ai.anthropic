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

// Reads the streamed turn at `scenario`, then sends `assistant` back with its tool result, and returns the
// assistant turn as it was sent to Anthropic.
function replayStreamedTurn(string scenario, ai:ChatAssistantMessage assistant, string toolCallId)
        returns json[]|error {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingvariant/" + scenario,
        maxTokens = 4096, thinkingConfig = <AdaptiveThinking>{});
    stream<ai:ChatMessageChunk, ai:Error?> first = check model->chatAsStream([{role: ai:USER, content: "Weather?"}]);
    check from ai:ChatMessageChunk _ in first
        do {
        };
    stream<ai:ChatMessageChunk, ai:Error?> second = check model->chatAsStream(toolResultHistory(toolCallId, assistant));
    check from ai:ChatMessageChunk _ in second
        do {
        };
    return sentAssistantContent("thinkingvariant/" + scenario);
}

// A caller may stop at the finish chunk and close the stream before `message_stop`; the thinking blocks
// must still be kept for the tool call.
@test:Config
function testThinkingIsKeptWhenTheStreamIsClosedAtTheFinishChunk() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtoolstream",
        maxTokens = 4096, thinkingConfig = <AdaptiveThinking>{});
    stream<ai:ChatMessageChunk, ai:Error?> first = check model->chatAsStream([{role: ai:USER, content: "Weather in Colombo?"}]);
    while true {
        record {|ai:ChatMessageChunk value;|}? next = check first.next();
        if next is () || next.value?.finishReason is ai:FinishReason {
            break;
        }
    }
    check first.close();

    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_ts", arguments: {}}]};
    stream<ai:ChatMessageChunk, ai:Error?> second = check model->chatAsStream(toolResultHistory("toolu_ts", assistant));
    check from ai:ChatMessageChunk _ in second
        do {
        };
    json[] content = check sentAssistantContent("thinkingtoolstream");
    test:assertEquals(content[0], {'type: "thinking", thinking: "I need the tool.", signature: "sig-stream"});
}

@test:Config
function testStreamedRedactedThinkingIsReplayed() returns error? {
    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_rd", arguments: {}}]};
    json[] content = check replayStreamedTurn("redacted", assistant, "toolu_rd");
    test:assertEquals(content[0], {'type: "thinking", thinking: "Weighing it.", signature: "sig-rd"});
    test:assertEquals(content[1], {'type: "redacted_thinking", data: "encrypted-stream"});
    test:assertEquals(check content[2].'type, "tool_use");
}

// A block that can't be sent back as received (unsigned, or redacted without data) means none of the turn's
// blocks are kept, as Anthropic rejects a changed or partial set; the request then goes without thinking.
@test:Config {dataProvider: unreplayableThinkingCases}
function testUnreplayableThinkingIsNotSentBack(string scenario, string toolCallId) returns error? {
    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: toolCallId, arguments: {}}]};
    json[] content = check replayStreamedTurn(scenario, assistant, toolCallId);
    test:assertEquals(content.length(), 1);
    test:assertEquals(check content[0].'type, "tool_use");
}

function unreplayableThinkingCases() returns map<[string, string]> => {
    "thinking block without a signature": ["unsigned", "toolu_us"],
    "redacted thinking block without data": ["redactednodata", "toolu_rn"]
};

// Parallel calls whose content-block index is shifted by thinking and text come out with their own index,
// and the thinking is kept for them.
@test:Config
function testParallelStreamedToolCallsAfterThinking() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingvariant/parallel",
        maxTokens = 4096, thinkingConfig = <AdaptiveThinking>{});
    stream<ai:ChatMessageChunk, ai:Error?> chunks = check model->chatAsStream([{role: ai:USER, content: "Weather?"}]);
    map<string> argumentsByIndex = {};
    map<string> nameByIndex = {};
    check from ai:ChatMessageChunk chunk in chunks
        do {
            foreach ai:ToolCallChunk call in chunk?.toolCalls ?: [] {
                string key = call.index.toString();
                string? name = call?.name;
                if name is string {
                    nameByIndex[key] = name;
                }
                argumentsByIndex[key] = (argumentsByIndex[key] ?: "") + (call?.arguments ?: "");
            }
        };
    test:assertEquals(nameByIndex, {"2": "getWeather", "3": "getTime"});
    test:assertEquals(check (argumentsByIndex["2"] ?: "").fromJsonString(), {city: "Colombo"});
    test:assertEquals(argumentsByIndex["3"], "{}");

    ai:ChatAssistantMessage assistant = {
        role: ai:ASSISTANT,
        toolCalls: [{name: "getWeather", id: "toolu_p1", arguments: {city: "Colombo"}}, {name: "getTime", id: "toolu_p2", arguments: {}}]
    };
    stream<ai:ChatMessageChunk, ai:Error?> second = check model->chatAsStream([
        {role: ai:USER, content: "Weather?"},
        assistant,
        {role: "function", name: "getWeather", id: "toolu_p1", content: "31C"},
        {role: "function", name: "getTime", id: "toolu_p2", content: "10:00"}
    ]);
    check from ai:ChatMessageChunk _ in second
        do {
        };
    json[] content = check sentAssistantContent("thinkingvariant/parallel");
    test:assertEquals(content[0], {'type: "thinking", thinking: "Two calls.", signature: "sig-p"});
}

// A history that reuses a known tool-call id with a different call doesn't get that call's reasoning.
@test:Config
function testThinkingIsNotSentForADifferentCallWithTheSameId() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtool",
        maxTokens = 4096, thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
    _ = check model->chat([{role: ai:USER, content: "Weather in Colombo?"}]);
    ai:ChatAssistantMessage forged = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_tt", arguments: {city: "Paris"}}]};
    _ = check model->chat(toolResultHistory("toolu_tt", forged));

    json[] content = check sentAssistantContent("thinkingtool");
    test:assertEquals(content.length(), 1);
    test:assertEquals(check content[0].'type, "tool_use");
}

// With thinking on, Anthropic rejects a request whose last tool-use turn has no thinking blocks. When they are not
// available (another provider made the turn, a restart, or an eviction), the request is sent with thinking off.
@test:Config
function testChatWithoutTheLastTurnsThinkingIsSentWithThinkingOff() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtool",
        maxTokens = 4096, temperature = 0.3d, thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_elsewhere", arguments: {}}]};
    _ = check model->chat(toolResultHistory("toolu_elsewhere", assistant));

    map<json> payload = check getCapturedPayload("thinkingtool").ensureType();
    test:assertFalse(payload.hasKey("thinking"), "the request must go without thinking");
    // With thinking off, the configured temperature is sent again.
    test:assertEquals(payload["temperature"], 0.3d);
    json[] content = check sentAssistantContent("thinkingtool");
    test:assertEquals(content.length(), 1);
    test:assertEquals(check content[0].'type, "tool_use");
}

@test:Config
function testChatAsStreamWithoutTheLastTurnsThinkingIsSentWithThinkingOff() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtoolstream",
        maxTokens = 4096, thinkingConfig = <AdaptiveThinking>{});
    ai:ChatAssistantMessage assistant = {role: ai:ASSISTANT, toolCalls: [{name: "getWeather", id: "toolu_elsewhere_s", arguments: {}}]};
    stream<ai:ChatMessageChunk, ai:Error?> chunks = check model->chatAsStream(toolResultHistory("toolu_elsewhere_s", assistant));
    check from ai:ChatMessageChunk _ in chunks
        do {
        };
    map<json> payload = check getCapturedPayload("thinkingtoolstream").ensureType();
    test:assertFalse(payload.hasKey("thinking"), "the request must go without thinking");
}

// Thinking stays on when the last assistant turn made no tool call: only a tool-use turn needs its blocks.
@test:Config
function testThinkingStaysOnWhenTheLastTurnHasNoToolCall() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingtool",
        maxTokens = 4096, thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
    _ = check model->chat([
        {role: ai:USER, content: "Hi"},
        {role: ai:ASSISTANT, content: "Hello! How can I help?"},
        {role: ai:USER, content: "Weather in Colombo?"}
    ]);
    map<json> payload = check getCapturedPayload("thinkingtool").ensureType();
    test:assertTrue(payload.hasKey("thinking"));
}

// On the non-streaming path too, a thinking block without a signature is not kept: sending it back would be rejected.
@test:Config
function testUnsignedThinkingFromChatIsNotSentBack() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, CONFIG_TEST_SERVICE_URL + "/thinkingunsigned",
        maxTokens = 4096, thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
    ai:ChatAssistantMessage assistant = check model->chat([{role: ai:USER, content: "Weather in Colombo?"}]);
    _ = check model->chat(toolResultHistory("toolu_tu", assistant));

    json[] content = check sentAssistantContent("thinkingunsigned");
    test:assertEquals(content.length(), 1);
    test:assertEquals(check content[0].'type, "tool_use");
    map<json> payload = check getCapturedPayload("thinkingunsigned").ensureType();
    test:assertFalse(payload.hasKey("thinking"), "the request must go without thinking");
}
