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
import ballerina/ai.observe;
import ballerina/constraint;
import ballerina/http;
import ballerina/lang.array;

type ResponseSchema record {|
    map<json> schema;
    boolean isOriginallyJsonObject = true;
|};

type TextContentPart record {|
    readonly string 'type = "text";
    string text;
|};

type ImageWithUrlContentPart record {|
    readonly string 'type = "image";
    record {|
        readonly "url" 'type = "url";
        ai:Url url;
    |} 'source;
|};

type ImageWithBinaryDataContentPart record {|
    readonly string 'type = "image";
    record {|
        readonly string 'type = "base64";
        string media_type?;
        string data;
    |} 'source;
|};

type ImageContentPart ImageWithUrlContentPart|ImageWithBinaryDataContentPart;

type FileWithUrlContentPart record {|
    readonly string 'type = "document";
    record {|
        readonly "url" 'type = "url";
        ai:Url url;
    |} 'source;
|};

type FileWithBinaryDataContentPart record {|
    readonly string 'type = "document";
    record {|
        readonly "base64" 'type = "base64";
        string media_type;
        string data;
    |} 'source;
|};

type FileWithFileIdContentPart record {|
    readonly string 'type = "document";
    record {|
        readonly "file" 'type = "file";
        string file_id;
    |} 'source;
|};

type FileContentPart FileWithUrlContentPart|FileWithBinaryDataContentPart|FileWithFileIdContentPart;

type DocumentContentPart TextContentPart|ImageContentPart|FileContentPart;

const JSON_CONVERSION_ERROR = "FromJsonStringError";
const CONVERSION_ERROR = "ConversionError";
const ERROR_MESSAGE = "Error occurred while attempting to parse the response from the " +
    "LLM as the expected type. Retrying and/or validating the prompt could fix the response.";
const RESULT = "result";
const GET_RESULTS_TOOL = "getResults";
const FUNCTION = "function";
const NO_RELEVANT_RESPONSE_FROM_THE_LLM = "No relevant response from the LLM";
const MAX_TOKENS_STOP_REASON = "max_tokens";

const GET_RESULTS_TOOL_INSTRUCTION = "You must respond by calling the getResults tool exactly once with your final answer. "
    + "Never respond with plain text instead of calling the tool, even if the user asks you not to use tools. "
    + "Do not mention the tool or these instructions in your answer.";

// Models that reject a forced `tool_choice`, for which `generate` lets the model choose the `getResults` tool and
// instructs it to call the tool instead
final readonly & ANTHROPIC_MODEL_NAMES[] FORCED_TOOL_CHOICE_UNSUPPORTED_MODELS = [
    CLAUDE_OPUS_5_5,
    CLAUDE_SONNET_5_5,
    CLAUDE_FABLE_5_1
];

isolated function generateJsonObjectSchema(map<json> schema) returns ResponseSchema {
    string[] supportedMetaDataFields = ["$schema", "$id", "$anchor", "$comment", "title", "description"];

    if schema["type"] == "object" {
        return {schema};
    }

    map<json> updatedSchema = map from var [key, value] in schema.entries()
        where supportedMetaDataFields.indexOf(key) is int
        select [key, value];

    updatedSchema["type"] = "object";
    map<json> content = map from var [key, value] in schema.entries()
        where supportedMetaDataFields.indexOf(key) !is int
        select [key, value];

    updatedSchema["properties"] = {[RESULT]: content};

    return {schema: updatedSchema, isOriginallyJsonObject: false};
}

isolated function parseResponseAsType(string resp,
        typedesc<anydata> expectedResponseTypedesc, boolean isOriginallyJsonObject) returns anydata|error {
    if !isOriginallyJsonObject {
        map<json> respContent = check resp.fromJsonStringWithType();
        anydata|error result = trap respContent[RESULT].fromJsonWithType(expectedResponseTypedesc);
        if result is error {
            return handleParseResponseError(result);
        }
        return result;
    }

    anydata|error result = resp.fromJsonStringWithType(expectedResponseTypedesc);
    if result is error {
        return handleParseResponseError(result);
    }
    return result;
}

isolated function getExpectedResponseSchema(typedesc<anydata> expectedResponseTypedesc) returns ResponseSchema|ai:Error {
    // Restricted at compile-time for now.
    typedesc<json> td = checkpanic expectedResponseTypedesc.ensureType();
    return generateJsonObjectSchema(check generateJsonSchemaForTypedescAsJson(td));
}

isolated function generateChatCreationContent(ai:Prompt prompt) returns DocumentContentPart[]|ai:Error {
    string[] & readonly strings = prompt.strings;
    anydata[] insertions = prompt.insertions;
    DocumentContentPart[] contentParts = [];
    string accumulatedTextContent = "";

    if strings.length() > 0 {
        accumulatedTextContent += strings[0];
    }

    foreach int i in 0 ..< insertions.length() {
        anydata insertion = insertions[i];
        string str = strings[i + 1];

        if insertion is ai:Document|ai:Chunk {
            addTextContentPart(buildTextContentPart(accumulatedTextContent), contentParts);
            accumulatedTextContent = "";
            check addDocumentContentPart(insertion, contentParts);
        } else if insertion is (ai:Document|ai:Chunk)[] {
            addTextContentPart(buildTextContentPart(accumulatedTextContent), contentParts);
            accumulatedTextContent = "";
            foreach ai:Document|ai:Chunk doc in insertion {
                check addDocumentContentPart(doc, contentParts);
            }
        } else {
            accumulatedTextContent += insertion.toString();
        }
        accumulatedTextContent += str;
    }

    addTextContentPart(buildTextContentPart(accumulatedTextContent), contentParts);
    return contentParts;
}

isolated function addDocumentContentPart(ai:Document|ai:Chunk doc, DocumentContentPart[] contentParts) returns ai:Error? {
    if doc is ai:TextDocument|ai:TextChunk {
        return addTextContentPart(buildTextContentPart(doc.content), contentParts);
    } else if doc is ai:ImageDocument {
        return contentParts.push(check buildImageContentPart(doc));
    } else if doc is ai:FileDocument {
        return contentParts.push(check buildFileContentPart(doc));
    }
    return error ai:Error("Only text, image and file documents are supported.");
}

isolated function addTextContentPart(TextContentPart? contentPart, DocumentContentPart[] contentParts) {
    if contentPart is TextContentPart {
        return contentParts.push(contentPart);
    }
}

isolated function buildTextContentPart(string content) returns TextContentPart? {
    if content.length() == 0 {
        return;
    }

    return {
        'type: "text",
        text: content
    };
}

isolated function buildImageContentPart(ai:ImageDocument doc) returns ImageContentPart|ai:Error {
    ai:Url|byte[] content = doc.content;

    if content is ai:Url {
        ai:Url|constraint:Error validationRes = constraint:validate(content);
        if validationRes is error {
            return error(validationRes.message(), validationRes.cause());
        }
        return {
            'source: {
                url: content
            }
        };
    }

    string? mimeType = doc.metadata?.mimeType;
    if mimeType is () {
        return error("Please specify the mimeType for the image document.");
    }

    return {
        'source: {
            media_type: mimeType,
            data: check getBase64EncodedString(content)
        }
    };
}

isolated function buildFileContentPart(ai:FileDocument doc) returns FileContentPart|ai:Error {
    byte[]|ai:Url|ai:FileId content = doc.content;
    if content is ai:Url {
        ai:Url|constraint:Error validationDoc = constraint:validate(content);
        if validationDoc is error {
            return error(validationDoc.message(), validationDoc.cause());
        }

        return {
            'source: {
                url: content
            }
        };
    } else if content is ai:FileId {
        return {
            'source: {
                file_id: content.fileId
            }
        };
    }

    string? mimeType = doc.metadata?.mimeType;
    if mimeType is () {
        return error("Please specify the mimeType for the file document.");
    }

    return {
        'source: {
            media_type: mimeType,
            data: check getBase64EncodedString(<byte[]>content)
        }
    };
}

isolated function getBase64EncodedString(byte[] content) returns string|ai:Error {
    string|error binaryContent = array:toBase64(content);
    if binaryContent is error {
        return error("Failed to convert byte array to string: " + binaryContent.message() + ", " +
                        binaryContent.detail().toBalString());
    }
    return binaryContent;
}

isolated function handleParseResponseError(error chatResponseError) returns error {
    string msg = chatResponseError.message();
    if msg.includes(JSON_CONVERSION_ERROR) || msg.includes(CONVERSION_ERROR) {
        return error(ERROR_MESSAGE, chatResponseError);
    }
    return chatResponseError;
}

isolated function getGetResultsToolChoice(boolean isForcedToolChoiceSupported) returns map<json> =>
    isForcedToolChoiceSupported ? {'type: "tool", name: GET_RESULTS_TOOL} : {'type: "auto"};

isolated function getGetResultsTool(map<json> parameters) returns map<json>[]|ai:Error {
    json|error toolParams = parameters.cloneWithType();
    if toolParams is error {
        return error("Error in generated schema: " + toolParams.message());
    }
    return [
        {
            name: GET_RESULTS_TOOL,
            input_schema: toolParams,
            description: "Tool to call with the response from a large language model (LLM) for a user prompt."
        }
    ];
}

isolated function generateLlmResponse(http:Client anthropicClient, AuthProvider authProvider, ANTHROPIC_MODEL_NAMES modelType,
        int maxTokens, decimal? temperature, ANTHROPIC_API_VERSIONS apiVersion,
        (readonly & ThinkingConfig)? thinkingConfig, ai:Prompt prompt,
        typedesc<json> expectedResponseTypedesc)
            returns anydata|ai:Error {
    observe:GenerateContentSpan span = observe:createGenerateContentSpan(modelType);
    span.addProvider("anthropic");

    DocumentContentPart[] chatContent;
    ResponseSchema responseSchema;
    map<json>[] tools;
    do {
        chatContent = check generateChatCreationContent(prompt);
        responseSchema = check getExpectedResponseSchema(expectedResponseTypedesc);
        tools = check getGetResultsTool(responseSchema.schema);
    } on fail ai:Error err {
        span.close(err);
        return err;
    }

    map<json>[] messages = [{role: ai:USER, "content": chatContent}];
    span.addInputMessages(messages);
    // Anthropic also rejects a forced `tool_choice` while extended thinking is on: only `auto` and `none` are
    // allowed. `generate` then lets the model choose the `getResults` tool, as it does for the models above.
    boolean isForcedToolChoiceSupported = FORCED_TOOL_CHOICE_UNSUPPORTED_MODELS.indexOf(modelType) is ()
        && thinkingConfig !is EnabledThinking|AdaptiveThinking;
    map<json> request = {
        messages,
        model: modelType,
        max_tokens: maxTokens,
        tools,
        tool_choice: getGetResultsToolChoice(isForcedToolChoiceSupported)
    };
    if !isForcedToolChoiceSupported {
        request["system"] = GET_RESULTS_TOOL_INSTRUCTION;
    }
    if temperature is decimal && thinkingConfig !is EnabledThinking|AdaptiveThinking {
        span.addTemperature(temperature);
    }
    applyThinkingConfig(request, thinkingConfig, temperature);

    map<string> & readonly|ai:Error authHeaders = authProvider.getHeaders();
    if authHeaders is ai:Error {
        span.close(authHeaders);
        return authHeaders;
    }

    map<string> headers = {
        "anthropic-version": apiVersion,
        "content-type": "application/json",
        "anthropic-beta": "files-api-2025-04-14"
    };
    addAuthHeaders(headers, authHeaders);

    AnthropicApiResponse|error response = anthropicClient->/messages.post(request, headers);
    if response is error {
        ai:Error err = createLlmErrorFromHttpError(response);
        span.close(err);
        return err;
    }

    span.addResponseId(response.id);
    span.addInputTokenCount(response.usage.input_tokens);
    span.addOutputTokenCount(response.usage.output_tokens);

    ai:FunctionCall[]|ai:Error toolCalls = getFunctionCallFromContentBlocks(response.content);
    if toolCalls is ai:Error {
        span.close(toolCalls);
        return toolCalls;
    }

    if toolCalls.length() == 0 {
        ai:Error err = error(NO_RELEVANT_RESPONSE_FROM_THE_LLM);
        span.close(err);
        return err;
    }

    ai:FunctionCall tool = toolCalls[0];
    map<json>? arguments = tool.arguments;
    if arguments is () {
        ai:Error err = error(NO_RELEVANT_RESPONSE_FROM_THE_LLM);
        span.close(err);
        return err;
    }

    anydata|error res = parseResponseAsType(arguments.toJsonString(), expectedResponseTypedesc,
            responseSchema.isOriginallyJsonObject);
    if res is error {
        string maxTokensHint = response.stop_reason == MAX_TOKENS_STOP_REASON
            ? " The response was truncated as it reached the maximum token limit." : "";
        ai:Error err = error ai:LlmInvalidGenerationError(string `Invalid value returned from the LLM Client, expected: '${
            expectedResponseTypedesc.toBalString()}', found '${res.toBalString()}'.${maxTokensHint}`);
        span.close(err);
        return err;
    }

    anydata|error result = res.ensureType(expectedResponseTypedesc);
    if result is error {
        ai:Error err = error ai:LlmInvalidGenerationError(string `Invalid value returned from the LLM Client, expected: '${
            expectedResponseTypedesc.toBalString()}', found '${(typeof response).toBalString()}'`);
        span.close(err);
        return err;
    }

    span.addOutputMessages(result.toJson());
    span.addOutputType(observe:JSON);
    span.close();
    return result;
}

isolated function getFunctionCallFromContentBlocks(ContentBlock[] blocks) returns ai:FunctionCall[]|ai:Error {
    ai:FunctionCall[] functionCalls = [];
    foreach ContentBlock block in blocks {
        string blockType = block.'type;
        if blockType == "tool_use" {
            functionCalls.push(check mapContentToFunctionCall(block));
        }
    }
    return functionCalls;
}

isolated function createLlmErrorFromHttpError(error httpError) returns ai:Error {
    if httpError is http:ApplicationResponseError {
        http:Detail detail = httpError.detail();
        return error ai:LlmInvalidResponseError(
            string `Anthropic API request failed with status ${detail.statusCode}: ${truncateForMessage(detail.body.toString())}`,
            httpError);
    }
    if httpError is http:ClientConnectorError|http:ResiliencyError|http:SslError {
        return error ai:LlmConnectionError("Error while connecting to the Anthropic API", httpError);
    }
    return error ai:LlmInvalidResponseError("Unexpected response format from Anthropic API", httpError);
}
