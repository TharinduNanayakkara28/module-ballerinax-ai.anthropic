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

import ballerina/ai;
import ballerina/test;

const SERVICE_URL = "http://localhost:8080/llm/anthropic";
const STREAM_TEST_SERVICE_URL = "http://localhost:9090/streamtest/anthropic";
const STREAM_TEXT_ONLY_SERVICE_URL = "http://localhost:9091/streamtest/anthropic";
const STREAM_UNREACHABLE_SERVICE_URL = "http://localhost:9999/streamtest/anthropic";
const API_KEY = "not-a-real-api-key";
const ERROR_MESSAGE = "Error occurred while attempting to parse the response from the LLM as the expected type. Retrying and/or validating the prompt could fix the response.";
const RUNTIME_SCHEMA_NOT_SUPPORTED_ERROR_MESSAGE = "Runtime schema generation is not yet supported";

const STREAM_EDGE_SERVICE_URL = "http://localhost:9092/streamedge";

final ModelProvider claudeProvider = check new (API_KEY, CLAUDE_SONNET_4_6, SERVICE_URL);
final ModelProvider streamProvider = check new (API_KEY, CLAUDE_SONNET_4_6, STREAM_TEST_SERVICE_URL);
final ModelProvider textOnlyStreamProvider = check new (API_KEY, CLAUDE_SONNET_4_6, STREAM_TEXT_ONLY_SERVICE_URL);
final ModelProvider unreachableStreamProvider = check new (API_KEY, CLAUDE_SONNET_4_6, STREAM_UNREACHABLE_SERVICE_URL);
final ModelProvider errorEventProvider =
    check new (API_KEY, CLAUDE_SONNET_4_5, STREAM_EDGE_SERVICE_URL + "/errorevent");
final ModelProvider truncatedProvider =
    check new (API_KEY, CLAUDE_SONNET_4_5, STREAM_EDGE_SERVICE_URL + "/truncated");
final ModelProvider malformedProvider =
    check new (API_KEY, CLAUDE_SONNET_4_5, STREAM_EDGE_SERVICE_URL + "/malformed");
final ModelProvider plainTextErrorProvider =
    check new (API_KEY, CLAUDE_SONNET_4_5, STREAM_EDGE_SERVICE_URL + "/plaintexterror");
final ModelProvider partialUsageProvider =
    check new (API_KEY, CLAUDE_SONNET_4_5, STREAM_EDGE_SERVICE_URL + "/partialusage");

const CONFIG_TEST_SERVICE_URL = "http://localhost:9093/configtest";

// A thinking budget needs headroom under `maxTokens`, so this provider raises it above the
// 512 default.
final ModelProvider thinkingProvider = check new (API_KEY, CLAUDE_SONNET_4_5,
        CONFIG_TEST_SERVICE_URL + "/plain", maxTokens = 4096,
        thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
final ModelProvider thinkingStreamProvider = check new (API_KEY, CLAUDE_SONNET_4_5,
        CONFIG_TEST_SERVICE_URL + "/stream", maxTokens = 4096,
        thinkingConfig = <AdaptiveThinking>{});

@test:Config
function testGenerateMethodWithBasicReturnType() returns ai:Error? {
    int|error rating = claudeProvider->generate(`Rate this blog out of 10.
        Title: ${blog1.title}
        Content: ${blog1.content}`);
    test:assertEquals(rating, 4);
}

@test:Config
function testGenerateMethodWithBasicArrayReturnType() returns ai:Error? {
    int[]|error rating = claudeProvider->generate(`Evaluate this blogs out of 10.
        Title: ${blog1.title}
        Content: ${blog1.content}

        Title: ${blog1.title}
        Content: ${blog1.content}`);
    test:assertEquals(rating, [9, 1]);
}

@test:Config
function testGenerateMethodWithRecordReturnType() returns error? {
    Review|error result = claudeProvider->generate(`Please rate this blog out of ${"10"}.
        Title: ${blog2.title}
        Content: ${blog2.content}`);
    test:assertEquals(result, check reviewStr.fromJsonStringWithType(Review));
}

@test:Config
function testGenerateMethodWithTextDocument() returns ai:Error? {
    ai:TextDocument blog = {
        content: string `Title: ${blog1.title} Content: ${blog1.content}`
    };
    int maxScore = 10;

    int|error rating = claudeProvider->generate(`How would you rate this ${"blog"} content out of ${maxScore}. ${blog}.`);
    test:assertEquals(rating, 4);
}

type ReviewArray Review[];

@test:Config
function testGenerateMethodWithTextDocumentArray() returns error? {
    ai:TextDocument blog = {
        content: string `Title: ${blog1.title} Content: ${blog1.content}`
    };
    ai:TextDocument[] blogs = [blog, blog];
    int maxScore = 10;
    Review r = check reviewStr.fromJsonStringWithType(Review);

    ReviewArray|error result = claudeProvider->generate(`How would you rate these text blogs out of ${maxScore}. ${blogs}. Thank you!`);
    test:assertEquals(result, [r, r]);
}

@test:Config
function testGenerateMethodWithImageDocumentWithBinaryData() returns ai:Error? {
    ai:ImageDocument img = {
        content: sampleBinaryData
    };

    ai:ImageDocument img2 = {
        content: sampleBinaryData,
        metadata: {
            mimeType: "image/png"
        }
    };

    string|error description = claudeProvider->generate(`Describe the following image. ${img}.`);
    test:assertTrue(description is error);
    test:assertTrue((<error>description).message().includes("Please specify the mimeType for the image document."));

    description = claudeProvider->generate(`Describe the following image. ${img2}.`);
    test:assertEquals(description, "This is a sample image description.");
}

@test:Config
function testGenerateMethodWithImageDocumentWithUrl() returns ai:Error? {
    ai:ImageDocument img = {
        content: "https://example.com/image.jpg",
        metadata: {
            mimeType: "image/jpg"
        }
    };

    string|error description = claudeProvider->generate(`Describe the image. ${img}.`);
    test:assertEquals(description, "This is a sample image description.");
}

@test:Config
function testFileDocument() returns ai:Error? {
    ai:FileDocument pdf = {
        metadata: {
            mimeType: "application/pdf"
        },
        content: sampleBinaryData
    };

    ai:FileDocument pdf2 = {
        content: sampleBinaryData
    };

    ai:FileDocument pdf3 = {
        content: "https://sampleurl.com"
    };

    ai:FileDocument pdf4 = {
        content: "<invalid-url>"
    };

    ai:FileDocument pdf5 = {
        content: {fileId: "<file-id>"}
    };

    string|error description = claudeProvider->generate(`Describe the following pdf content. ${pdf}.`);
    test:assertEquals(description, "This is a sample pdf description.");

    string[]|error descriptions = claudeProvider->generate(`Describe the following pdf files. ${<ai:FileDocument[]>[pdf, pdf3]}.`);
    test:assertEquals(descriptions, ["This is a sample pdf description.", "This is a sample pdf description."]);

    description = claudeProvider->generate(`Describe the following pdf file. ${pdf5}.`);
    test:assertEquals(description, "This is a sample pdf description.");

    description = claudeProvider->generate(`Describe the following pdf file. ${pdf2}.`);
    if description is string {
        test:assertFail("Expected an error for missing mimeType in the file document.");
    }
    test:assertEquals(description.message(), "Please specify the mimeType for the file document.");

    description = claudeProvider->generate(`Describe the following pdf file. ${pdf4}.`);
    if description is string {
        test:assertFail("Expected an error for invalid URL in the file document.");
    }
    test:assertEquals(description.message(), "Must be a valid URL.");
}

@test:Config
function testUnsupportedAudioDocument() returns ai:Error? {
    ai:AudioDocument audioDoc = {
        content: sampleBinaryData
    };

    string|ai:Error description = claudeProvider->generate(`Describe the following audio file. ${audioDoc}.`);
    if description is string {
        test:assertFail("Expected an error for unsupported document in the file document.");
    }
    test:assertEquals(description.message(), "Only text, image and file documents are supported.");
}

@test:Config
function testGenerateMethodWithImageDocumentWithInvalidUrl() returns ai:Error? {
    ai:ImageDocument img = {
        content: "This-is-not-a-valid-url"
    };

    string|ai:Error description = claudeProvider->generate(`Please describe the image. ${img}.`);
    test:assertTrue(description is ai:Error);

    string actualErrorMessage = (<ai:Error>description).message();
    string expectedErrorMessage = "Must be a valid URL";
    test:assertTrue((<ai:Error>description).message().includes("Must be a valid URL"),
            string `expected '${expectedErrorMessage}', found ${actualErrorMessage}`);
}

@test:Config
function testGenerateMethodWithImageDocumentArray() returns ai:Error? {
    ai:ImageDocument img = {
        content: sampleBinaryData,
        metadata: {
            mimeType: "image/png"
        }
    };
    ai:ImageDocument img2 = {
        content: "https://example.com/image.jpg"
    };

    string[]|error descriptions = claudeProvider->generate(
        `Describe the following ${"2"} images. ${<ai:ImageDocument[]>[img, img2]}.`);
    test:assertEquals(descriptions, ["This is a sample image description.", "This is a sample image description."]);
}

@test:Config
function testGenerateMethodWithTextAndImageDocumentArray() returns ai:Error? {
    ai:ImageDocument img = {
        content: sampleBinaryData,
        metadata: {
            mimeType: "image/png"
        }
    };
    ai:TextDocument blog = {
        content: string `Title: ${blog1.title} Content: ${blog1.content}`
    };

    string[]|error descriptions = claudeProvider->generate(
        `Please describe the following image and the doc. ${<ai:Document[]>[img, blog]}.`);
    test:assertEquals(descriptions, ["This is a sample image description.", "This is a sample doc description."]);
}

@test:Config
function testGenerateMethodWithImageDocumentsandTextDocuments() returns ai:Error? {
    ai:ImageDocument img = {
        content: sampleBinaryData,
        metadata: {
            mimeType: "image/png"
        }
    };
    ai:TextDocument blog = {
        content: string `Title: ${blog1.title} Content: ${blog1.content}`
    };

    string[]|error descriptions = claudeProvider->generate(
        `${"Describe"} the following ${"text"} ${"document"} and image document. ${img}${blog}`);
    test:assertEquals(descriptions, ["This is a sample image description.", "This is a sample doc description."]);
}

@test:Config
function testGenerateMethodWithUnsupportedDocument() returns ai:Error? {
    ai:Document doc = {
        'type: "audio",
        content: "dummy-data"
    };

    string[]|error descriptions = claudeProvider->generate(`What is the content in this document. ${doc}.`);
    test:assertTrue(descriptions is error);
    test:assertTrue((<error>descriptions).message().includes("Only text, image and file documents are supported."));
}

@test:Config
function testGenerateMethodWithRecordArrayReturnType() returns error? {
    int maxScore = 10;
    Review r = check reviewStr.fromJsonStringWithType(Review);

    ReviewArray|error result = claudeProvider->generate(`Please rate this blogs out of ${maxScore}.
        [{Title: ${blog1.title}, Content: ${blog1.content}}, {Title: ${blog2.title}, Content: ${blog2.content}}]`);
    test:assertEquals(result, [r, r]);
}

@test:Config
function testGenerateMethodWithInvalidBasicType() returns ai:Error? {
    boolean|error rating = claudeProvider->generate(`What is ${1} + ${1}?`);
    test:assertTrue(rating is error);
    test:assertTrue((<error>rating).message().includes(ERROR_MESSAGE));
}

type ProductName record {|
    string name;
|};

@test:Config
function testGenerateMethodWithInvalidRecordType() returns ai:Error? {
    ProductName[]|map<string>|error rating = trap claudeProvider->generate(
                `Tell me name and the age of the top 10 world class cricketers`);
    string msg = (<error>rating).message();
    test:assertTrue(rating is error);
    test:assertTrue(msg.includes(RUNTIME_SCHEMA_NOT_SUPPORTED_ERROR_MESSAGE),
        string `expected error message to contain: ${RUNTIME_SCHEMA_NOT_SUPPORTED_ERROR_MESSAGE}, but found ${msg}`);
}

type ProductNameArray ProductName[];

@test:Config
function testGenerateMethodWithInvalidRecordArrayType2() returns ai:Error? {
    ProductNameArray|error rating = claudeProvider->generate(
                `Tell me name and the age of the top 10 world class cricketers`);
    test:assertTrue(rating is error);
    test:assertTrue((<error>rating).message().includes(ERROR_MESSAGE));
}

type Cricketers record {|
    string name;
|};

type Cricketers1 record {|
    string name;
|};

type Cricketers2 record {|
    string name;
|};

type Cricketers3 record {|
    string name;
|};

type Cricketers4 record {|
    string name;
|};

type Cricketers5 record {|
    string name;
|};

type Cricketers6 record {|
    string name;
|};

type Cricketers7 record {|
    string name;
|};

type Cricketers8 record {|
    string name;
|};

@test:Config
function testGenerateMethodWithStringUnionNull() returns error? {
    string? result = check claudeProvider->generate(`Give me a random joke`);
    test:assertTrue(result is string);
}

@test:Config
function testGenerateMethodWithRecUnionBasicType() returns error? {
    Cricketers|string result = check claudeProvider->generate(`Give me a random joke about cricketers`);
    test:assertTrue(result is string);
}

@test:Config
function testGenerateMethodWithRecUnionNull() returns error? {
    Cricketers1? result = check claudeProvider->generate(`Name a random world class cricketer in India`);
    test:assertTrue(result is Cricketers1);
}

@test:Config
function testGenerateMethodWithArrayOnly() returns error? {
    Cricketers2[] result = check claudeProvider->generate(`Name 10 world class cricketers in India`);
    test:assertTrue(result is Cricketers2[]);
}

@test:Config
function testGenerateMethodWithArrayUnionBasicType() returns error? {
    Cricketers3[]|string result = check claudeProvider->generate(`Name 10 world class cricketers as string`);
    test:assertTrue(result is Cricketers3[]);
}


@test:Config
function testGenerateMethodWithArrayUnionNull() returns error? {
    Cricketers4[]? result = check claudeProvider->generate(`Name 10 world class cricketers`);
    test:assertTrue(result is Cricketers4[]);
}

@test:Config
function testGenerateMethodWithArrayUnionRecord() returns ai:Error? {
    Cricketers5[]|Cricketers6|error result = claudeProvider->generate(`Name top 10 world class cricketers`);
    test:assertTrue(result is Cricketers5[]);
}

@test:Config
function testGenerateMethodWithArrayUnionRecord2() returns ai:Error? {
   Cricketers7[]|Cricketers8|error result = claudeProvider->generate(`Name a random world class cricketer`);
    test:assertTrue(result is Cricketers8);
}

@test:Config
function testChatAsStream() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?>|ai:Error result = streamProvider->chatAsStream([
        {role: ai:USER, content: "Say hello"}
    ]);
    test:assertFalse(result is ai:Error, "Expected a stream, got an error");
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream = check result;

    string content = "";
    string toolId = "";
    string toolName = "";
    string toolArgs = "";
    ai:FinishReason? finishReason = ();
    int chunkCount = 0;
    check from ai:ChatMessageChunk chunk in chunkStream
        do {
            chunkCount += 1;
            // `role` is required on every chunk of the stream, not only the first.
            test:assertEquals(chunk.role, ai:ASSISTANT);

            string? fragment = chunk.content;
            if fragment is string {
                content += fragment;
            }
            ai:ToolCallChunk[]? toolCalls = chunk.toolCalls;
            if toolCalls is ai:ToolCallChunk[] {
                foreach ai:ToolCallChunk toolCall in toolCalls {
                    string? id = toolCall?.id;
                    if id is string {
                        toolId = id;
                    }
                    string? name = toolCall?.name;
                    if name is string {
                        toolName = name;
                    }
                    string? args = toolCall?.arguments;
                    if args is string {
                        toolArgs += args;
                    }
                }
            }
            ai:FinishReason? reason = chunk.finishReason;
            if reason is ai:FinishReason {
                finishReason = reason;
            }
        };

    test:assertTrue(chunkCount > 0, "Expected at least one chunk from the stream");
    // Text fragments stream and accumulate.
    test:assertEquals(content, "Hello world");
    // Tool id/name arrive on the first fragment; the JSON argument fragments stream and
    // accumulate by index across subsequent chunks.
    test:assertEquals(toolId, "toolu_1");
    test:assertEquals(toolName, "get_weather");
    test:assertEquals(toolArgs, "{\"city\":\"Paris\"}");
    // Anthropic `tool_use` stop reason normalizes to `tool_calls`.
    test:assertEquals(finishReason, ai:TOOL_CALLS);
}

@test:Config
function testChatAsStreamTextOnlyWithStopFinishReason() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?>|ai:Error result = textOnlyStreamProvider->chatAsStream([
        {role: ai:USER, content: "Say hello"}
    ]);
    test:assertFalse(result is ai:Error, "Expected a stream, got an error");
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream = check result;

    string content = "";
    ai:FinishReason? finishReason = ();
    check from ai:ChatMessageChunk chunk in chunkStream
        do {
            test:assertEquals(chunk.role, ai:ASSISTANT);
            test:assertEquals(chunk.toolCalls, (), "Expected no tool calls in a text-only stream");
            string? fragment = chunk.content;
            if fragment is string {
                content += fragment;
            }
            ai:FinishReason? reason = chunk.finishReason;
            if reason is ai:FinishReason {
                finishReason = reason;
            }
        };

    test:assertEquals(content, "Hello world");
    // Anthropic `end_turn` stop reason normalizes to `stop`.
    test:assertEquals(finishReason, ai:STOP);
}

@test:Config
function testChatAsStreamConnectionError() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?>|ai:Error result = unreachableStreamProvider->chatAsStream([
        {role: ai:USER, content: "Say hello"}
    ]);
    test:assertTrue(result is ai:LlmConnectionError,
        "Expected an 'ai:LlmConnectionError' when the stream endpoint is unreachable");
}

@test:Config
function testGenerateAsStream() returns error? {
    stream<string, ai:Error?>|ai:Error result = streamProvider->generateAsStream(`Say hello`);
    test:assertFalse(result is ai:Error, "Expected a stream, got an error");
    stream<string, ai:Error?> textStream = check result;

    string collected = "";
    check from string fragment in textStream
        do {
            collected += fragment;
        };
    // generateAsStream yields only non-empty `content` fragments; tool-call/finish-only
    // chunks carry no text.
    test:assertEquals(collected, "Hello world");
}

// `thinkingConfig` must reach every request path. `generate` builds its payload separately
// from `chat`/`chatAsStream`, so it is the one that previously dropped the setting silently.
@test:Config
function testThinkingConfigAppliesToGenerate() returns error? {
    string _ = check thinkingProvider->generate(`Say hello`);
    map<json> payload = check getCapturedPayload("generate").ensureType();
    test:assertEquals(payload["thinking"], {'type: "enabled", budget_tokens: 2048},
            "'generate' must send the configured thinking block");
    test:assertFalse(payload.hasKey("temperature"),
            "'temperature' must be omitted while extended thinking is active");
}

// The providers above set no `temperature`, which hides the case that matters: a configured `temperature`
// next to `thinkingConfig`. Anthropic rejects any value but 1 while thinking is on, so it must not be sent.
final ModelProvider thinkingWithTemperatureProvider = check new (API_KEY, CLAUDE_SONNET_4_5,
        CONFIG_TEST_SERVICE_URL + "/plain", maxTokens = 4096, temperature = 0.5d,
        thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
final ModelProvider noThinkingProvider = check new (API_KEY, CLAUDE_SONNET_4_5,
        CONFIG_TEST_SERVICE_URL + "/plain", maxTokens = 4096, temperature = 0.5d);

@test:Config
function testChatDropsConfiguredTemperatureWhileThinking() returns error? {
    ai:ChatAssistantMessage _ = check thinkingWithTemperatureProvider->chat([{role: ai:USER, content: "Say hello"}]);
    map<json> payload = check getCapturedPayload("chat").ensureType();
    test:assertTrue(payload.hasKey("thinking"), "The thinking block must be sent");
    test:assertFalse(payload.hasKey("temperature"),
            "A configured 'temperature' must not be sent with extended thinking on");
}

@test:Config
function testGenerateDropsConfiguredTemperatureWhileThinking() returns error? {
    string _ = check thinkingWithTemperatureProvider->generate(`Say hello`);
    map<json> payload = check getCapturedPayload("generate").ensureType();
    test:assertFalse(payload.hasKey("temperature"),
            "A configured 'temperature' must not be sent with extended thinking on");
}

// Anthropic rejects a forced `tool_choice` while thinking is on, so `generate` lets the model choose the tool.
@test:Config
function testGenerateDoesNotForceToolChoiceWhileThinking() returns error? {
    string _ = check thinkingProvider->generate(`Say hello`);
    map<json> payload = check getCapturedPayload("generate").ensureType();
    test:assertEquals(payload["tool_choice"], {'type: "auto"}, "A forced tool choice is not allowed with thinking");
    test:assertTrue(payload.hasKey("system"), "Without a forced tool choice the instruction must say to use the tool");
}

// Without thinking, `generate` keeps forcing the tool and `chat` keeps sending the temperature.
@test:Config
function testNoThinkingKeepsForcedToolChoiceAndTemperature() returns error? {
    string _ = check noThinkingProvider->generate(`Say hello`);
    map<json> generatePayload = check getCapturedPayload("generate").ensureType();
    test:assertEquals(generatePayload["tool_choice"], {'type: "tool", name: "getResults"});
    test:assertEquals(generatePayload["temperature"], 0.5d);
    ai:ChatAssistantMessage _ = check noThinkingProvider->chat([{role: ai:USER, content: "Say hello"}]);
    map<json> chatPayload = check getCapturedPayload("chat").ensureType();
    test:assertEquals(chatPayload["temperature"], 0.5d);
}

@test:Config
function testThinkingConfigAppliesToChat() returns error? {
    ai:ChatAssistantMessage _ = check thinkingProvider->chat([{role: ai:USER, content: "Say hello"}]);
    map<json> payload = check getCapturedPayload("chat").ensureType();
    test:assertEquals(payload["thinking"], {'type: "enabled", budget_tokens: 2048},
            "'chat' must send the configured thinking block");
    test:assertFalse(payload.hasKey("temperature"),
            "'temperature' must be omitted while extended thinking is active");
}

@test:Config
function testThinkingConfigAppliesToChatAsStream() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream =
        check thinkingStreamProvider->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    check chunkStream.close();
    map<json> payload = check getCapturedPayload("chatAsStream").ensureType();
    test:assertEquals(payload["thinking"], {'type: "adaptive"},
            "'chatAsStream' must send the configured thinking block");
    test:assertFalse(payload.hasKey("temperature"),
            "'temperature' must be omitted while extended thinking is active");
}

// Without a thinking config the provider must send a configured `temperature` as before.
@test:Config
function testTemperatureSentWhenThinkingIsOff() returns error? {
    ModelProvider temperatureProvider = check new (API_KEY, CLAUDE_SONNET_4_6, STREAM_TEST_SERVICE_URL, temperature = 0.7d);
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream =
        check temperatureProvider->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    check chunkStream.close();
    map<json> payload = check getCapturedPayload("streamtest").ensureType();
    test:assertFalse(payload.hasKey("thinking"), "No thinking block must be sent when unconfigured");
    test:assertEquals(payload["temperature"], 0.7d);
}

// `temperature` is optional: when it is not configured, it must not be sent at all.
@test:Config
function testTemperatureOmittedWhenNotConfigured() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream =
        check streamProvider->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    check chunkStream.close();
    map<json> payload = check getCapturedPayload("streamtest").ensureType();
    test:assertFalse(payload.hasKey("temperature"), "An unconfigured temperature must not be sent");
}

// Anthropic requires 1024 <= budget_tokens < max_tokens. Rejecting at construction beats an
// opaque HTTP failure on every later call - especially since the default maxTokens (512) is
// below the minimum budget, making every unvalidated 'enabled' config fail.
@test:Config
function testThinkingBudgetMustBeBelowMaxTokens() returns error? {
    ModelProvider|ai:Error provider = new (API_KEY, CLAUDE_SONNET_4_5, SERVICE_URL,
            maxTokens = 1500, thinkingConfig = <EnabledThinking>{budget_tokens: 2048});
    test:assertTrue(provider is ai:Error, "A budget above 'maxTokens' must be rejected");
    if provider is ai:Error {
        test:assertTrue(provider.message().includes("must be less than 'maxTokens'"),
                "Unexpected message: " + provider.message());
    }
}

@test:Config
function testThinkingBudgetMustMeetMinimum() returns error? {
    ModelProvider|ai:Error provider = new (API_KEY, CLAUDE_SONNET_4_5, SERVICE_URL,
            maxTokens = 4096, thinkingConfig = <EnabledThinking>{budget_tokens: 512});
    test:assertTrue(provider is ai:Error, "A budget below the 1024 minimum must be rejected");
    if provider is ai:Error {
        test:assertTrue(provider.message().includes("at least 1024"),
                "Unexpected message: " + provider.message());
    }
}

// The thinking budget must be strictly below `maxTokens`: the smallest legal budget (1024)
// cannot fit under a `maxTokens` of 1024.
@test:Config
function testThinkingRejectedWhenMaxTokensLeavesNoRoom() returns error? {
    ModelProvider|ai:Error provider = new (API_KEY, CLAUDE_SONNET_4_5, SERVICE_URL, maxTokens = 1024,
            thinkingConfig = <EnabledThinking>{budget_tokens: 1024});
    test:assertTrue(provider is ai:Error,
            "A 'maxTokens' that leaves no room for the thinking budget must be rejected");
}

// The default `maxTokens` (4096) is large enough for the smallest legal thinking budget.
@test:Config
function testThinkingAcceptedWithDefaultMaxTokens() returns error? {
    ModelProvider|ai:Error provider = new (API_KEY, CLAUDE_SONNET_4_5, SERVICE_URL,
            thinkingConfig = <EnabledThinking>{budget_tokens: 1024});
    test:assertTrue(provider is ModelProvider, "A 1024 thinking budget fits under the default 'maxTokens'");
}

@test:Config
function testChatAsStreamSetsStreamFlag() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream =
        check streamProvider->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    check chunkStream.close();
    map<json> payload = check getCapturedPayload("streamtest").ensureType();
    test:assertEquals(payload["stream"], true, "'chatAsStream' must set the stream flag");
}

// A generation that fails mid-flight must surface as an error. The transport still reports
// success, so without this the caller silently receives a truncated answer.
@test:Config
function testGenerateAsStreamSurfacesMidStreamErrorEvent() returns error? {
    stream<string, ai:Error?> textStream = check errorEventProvider->generateAsStream(`Say hello`);
    string collected = "";
    error? result = from string fragment in textStream
        do {
            collected += fragment;
        };
    test:assertTrue(result is error, "A mid-stream 'error' event must not end the stream cleanly");
    if result is error {
        test:assertTrue(result.message().includes("overloaded_error"),
                "The Anthropic error type must be preserved, got: " + result.message());
        test:assertTrue(result.message().includes("Overloaded"),
                "The Anthropic error message must be preserved, got: " + result.message());
    }
}

@test:Config
function testGenerateAsStreamSurfacesTruncatedStream() returns error? {
    stream<string, ai:Error?> textStream = check truncatedProvider->generateAsStream(`Say hello`);
    error? result = from string _ in textStream
        do {
        };
    test:assertTrue(result is error, "A stream ending before 'message_stop' must raise an error");
    if result is error {
        test:assertTrue(result.message().includes("before the response was complete"),
                "Unexpected message: " + result.message());
    }
}

@test:Config
function testGenerateAsStreamSurfacesMalformedChunk() returns error? {
    stream<string, ai:Error?> textStream = check malformedProvider->generateAsStream(`Say hello`);
    error? result = from string _ in textStream
        do {
        };
    test:assertTrue(result is error, "A malformed chunk must not be silently skipped");
    if result is error {
        test:assertTrue(result.message().includes("malformed"),
                "Unexpected message: " + result.message());
        // The message must show what the server sent, not just the parser's internal error name.
        test:assertTrue(result.message().includes("{not-json"),
                "The offending payload must be in the message: " + result.message());
        test:assertFalse(result.message().includes("FromJsonStringError"),
                "The parser's internal error name must not leak: " + result.message());
    }
}

// An `error` event with a plain-text body (e.g. from a gateway) must be reported with that text,
// not as an opaque JSON-parsing failure.
@test:Config
function testChatAsStreamReportsPlainTextErrorEvent() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream =
        check plainTextErrorProvider->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    error? result = from ai:ChatMessageChunk _ in chunkStream
        do {
        };
    test:assertTrue(result is error, "A plain-text error event must surface as an error");
    if result is error {
        test:assertTrue(result.message().includes("error event"),
                "Unexpected message: " + result.message());
        test:assertTrue(result.message().includes("upstream connect error or disconnect/reset before headers"),
                "The server's text must be in the message: " + result.message());
        test:assertFalse(result.message().includes("FromJsonStringError"),
                "The parser's internal error name must not leak: " + result.message());
    }
}

@test:Config
function testGenerateAsStreamReportsPlainTextErrorEvent() returns error? {
    stream<string, ai:Error?> textStream = check plainTextErrorProvider->generateAsStream(`Say hello`);
    error? result = from string _ in textStream
        do {
        };
    test:assertTrue(result is error, "A plain-text error event must surface as an error");
    if result is error {
        test:assertTrue(result.message().includes("upstream connect error"),
                "Unexpected message: " + result.message());
    }
}

// A `cache_creation` object carrying only one of its two TTL buckets used to fail the whole
// `message_start` conversion, silently dropping every chunk's id and the prompt tokens.
@test:Config
function testChatAsStreamToleratesPartialUsageFields() returns error? {
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream =
        check partialUsageProvider->chatAsStream([{role: ai:USER, content: "hi"}]);

    string? id = ();
    string content = "";
    ai:FinishReason? finishReason = ();
    check from ai:ChatMessageChunk chunk in chunkStream
        do {
            string? chunkId = chunk.id;
            if chunkId is string {
                id = chunkId;
            }
            string? fragment = chunk.content;
            if fragment is string {
                content += fragment;
            }
            ai:FinishReason? reason = chunk.finishReason;
            if reason is ai:FinishReason {
                finishReason = reason;
            }
        };

    test:assertEquals(id, "msg_p", "Message id must survive a partial 'cache_creation'");
    test:assertEquals(content, "Hi", "Content must still stream despite a partial 'cache_creation'");
    test:assertEquals(finishReason, ai:STOP);
}

@test:Config
function testGenerateMethodWithTextChunk() returns error? {
    ai:TextChunk chunk = {
        content: string `Title: ${blog1.title} Content: ${blog1.content}`
    };
    ai:TextChunk[] chunks = [chunk, chunk];
    int maxScore = 10;

    int rating = check claudeProvider->generate(`How would you rate this text chunk content out of ${maxScore}. ${chunk}.`);
    test:assertEquals(rating, 4);

    ReviewArray result = check claudeProvider->generate(`How would you rate these text chunks out of ${maxScore}. ${chunks}. Thank you!`);
    test:assertEquals(result, [review, review]);
}

function invalidStreamCases() returns map<[string, string]> => {
    "message_stop that is not JSON": ["stopnotjson", "message_stop"],
    "message_stop that is not an event": ["stopnotrecord", "message_stop"],
    "malformed message_start": ["startmalformed", "message_start"],
    "text_delta without text": ["textmissing", "'text'"],
    "thinking_delta without thinking": ["thinkingmissing", "'thinking'"],
    "input_json_delta without partial_json": ["partialjsonmissing", "'partial_json'"],
    "tool_use without an id": ["tooluseidmissing", "'id'"],
    "tool_use without a name": ["toolusenamemissing", "'name'"]
};

// A stream that carries a malformed event must end with an error, even when a valid
// `message_stop` would otherwise make it look complete.
@test:Config {dataProvider: invalidStreamCases}
function testChatAsStreamFailsOnAnInvalidEvent(string scenario, string event) returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, string `${STREAM_EDGE_SERVICE_URL}/invalid/${scenario}`);
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream = check model->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    error? result = from ai:ChatMessageChunk _ in chunkStream
        do {
        };
    test:assertTrue(result is ai:LlmInvalidResponseError, string `${scenario}: the stream must fail, got ${result is error ? result.message() : "success"}`);
    if result is error {
        test:assertTrue(result.message().includes(event), string `${scenario}: the error must name '${event}': ${result.message()}`);
    }
}

// An `error` event must fail the stream even without data, instead of being skipped until a later
// `message_stop` makes the partial answer look complete.
@test:Config
function testChatAsStreamFailsOnAnErrorEventWithoutData() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, string `${STREAM_EDGE_SERVICE_URL}/invalid/errornodata`);
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream = check model->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    error? result = from ai:ChatMessageChunk _ in chunkStream
        do {
        };
    test:assertTrue(result is ai:LlmConnectionError, string `the stream must fail, got ${result is error ? result.message() : "success"}`);
    if result is error {
        test:assertTrue(result.message().includes("no data"), result.message());
    }
}

// A text stream cut off by `max_tokens` yields the text received, then ends with an error rather than
// passing the partial answer off as complete.
@test:Config
function testGenerateAsStreamReportsAnAnswerCutOffByMaxTokens() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, string `${STREAM_EDGE_SERVICE_URL}/invalid/maxtokens`);
    stream<string, ai:Error?> textStream = check model->generateAsStream(`Say hello`);
    string text = "";
    error? result = from string fragment in textStream
        do {
            text += fragment;
        };
    test:assertEquals(text, "Hi");
    test:assertTrue(result is ai:LlmInvalidGenerationError, string `expected an incomplete-answer error, got ${result is error ? result.message() : "success"}`);
}

// A stop reason with no `ai:FinishReason` of its own, such as `pause_turn`, still ends with a finish chunk.
@test:Config
function testChatAsStreamMapsAnUnknownStopReasonToOther() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, string `${STREAM_EDGE_SERVICE_URL}/invalid/pauseturn`);
    stream<ai:ChatMessageChunk, ai:Error?> chunkStream = check model->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    ai:FinishReason? finishReason = ();
    check from ai:ChatMessageChunk chunk in chunkStream
        do {
            ai:FinishReason? reason = chunk?.finishReason;
            if reason !is () {
                finishReason = reason;
            }
        };
    test:assertEquals(finishReason, ai:OTHER);
}

// A request rejected before the stream starts reports its status and Anthropic's error, as `chat` does,
// and isn't mistaken for a connection failure.
@test:Config
function testChatAsStreamReportsARejectedRequest() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, string `${STREAM_EDGE_SERVICE_URL}/badrequest`);
    stream<ai:ChatMessageChunk, ai:Error?>|ai:Error result = model->chatAsStream([{role: ai:USER, content: "Say hello"}]);
    if result !is ai:Error {
        test:assertFail("Expected the rejected request to fail");
    }
    test:assertTrue(result is ai:LlmInvalidResponseError, result.message());
    test:assertTrue(result.message().includes("status 400"), result.message());
    test:assertTrue(result.message().includes("max_tokens: field required"), result.message());
}

// `generateAsStream` builds its request as `generate` does, Files API beta header included.
@test:Config
function testGenerateAsStreamSendsTheFilesApiBetaHeader() returns error? {
    ModelProvider model = check new (API_KEY, CLAUDE_SONNET_4_5, string `${CONFIG_TEST_SERVICE_URL}/betaheader`);
    stream<string, ai:Error?> text = check model->generateAsStream(`Say hello`);
    check from string _ in text
        do {
        };
    test:assertEquals(getCapturedPayload("betaheader"), "files-api-2025-04-14");
}

// A JSON error event's message is capped, so a gateway can't put any amount of text into the error.
@test:Config
function testStreamErrorMessageIsCapped() {
    ai:Error err = toStreamError({'type: "error", 'error: {'type: "overloaded_error", message: string:'join("", ...from int _ in 0 ..< 500 select "x")}});
    test:assertTrue(err.message().length() < 300, err.message().length().toString());
    test:assertTrue(err.message().endsWith("..."), err.message());
}
