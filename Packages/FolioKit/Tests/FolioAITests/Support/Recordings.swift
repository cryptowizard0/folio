import Foundation

/// SSE responses in the shape the two services actually send (recorded, then trimmed to the fields that matter).
enum Recording {
    /// An Anthropic Messages API stream. `thinking` adds an extended-thinking block before the text, as Claude sends
    /// it when thinking is on.
    static func anthropic(_ pieces: [String], stopReason: String = "end_turn", thinking: Bool = false,
                          inputTokens: Int = 120, outputTokens: Int = 15) -> String {
        var events: [(String, String)] = [
            ("message_start", #"{"type":"message_start","message":{"id":"msg_01XFDUDYJgAACzvnptvVoYEL","type":"message","role":"assistant","content":[],"model":"claude-sonnet-4-5","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":\#(inputTokens),"output_tokens":1}}}"#),
        ]
        var index = 0
        if thinking {
            events += [
                ("content_block_start", #"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#),
                ("content_block_delta", #"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"用户想要一个总结，我先通读全文。"}}"#),
                ("content_block_delta", #"{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"EqQBCgIYAhIM1gbcDa9GJwZA2b3hGgxBdjrkzLoky3dl1pkiMOYds"}}"#),
                ("content_block_stop", #"{"type":"content_block_stop","index":0}"#),
            ]
            index = 1
        }
        events.append(("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"text","text":""}}"#))
        events.append(("ping", #"{"type": "ping"}"#))
        for piece in pieces {
            events.append(("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"text_delta","text":\#(json(piece))}}"#))
        }
        events += [
            ("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#),
            ("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"\#(stopReason)","stop_sequence":null},"usage":{"output_tokens":\#(outputTokens)}}"#),
            ("message_stop", #"{"type":"message_stop"}"#),
        ]
        return events.map { "event: \($0.0)\ndata: \($0.1)\n\n" }.joined()
    }

    /// An OpenAI-compatible chat-completions stream. `reasoning` adds `reasoning_content` deltas first, as DeepSeek's
    /// reasoner and other compatible servers send them. `usage` adds the final usage chunk some gateways send unasked.
    static func openAI(_ pieces: [String], finishReason: String = "stop", reasoning: Bool = false,
                       usage: (prompt: Int, completion: Int)? = nil) -> String {
        var chunks: [String] = [
            #"{"id":"chatcmpl-9x","object":"chat.completion.chunk","created":1733900000,"model":"gpt-4o-mini","choices":[{"index":0,"delta":{"role":"assistant","content":""},"logprobs":null,"finish_reason":null}]}"#,
        ]
        if reasoning {
            chunks.append(#"{"id":"chatcmpl-9x","object":"chat.completion.chunk","created":1733900000,"model":"deepseek-reasoner","choices":[{"index":0,"delta":{"content":null,"reasoning_content":"先想一想这段话的意思。"},"logprobs":null,"finish_reason":null}]}"#)
        }
        for piece in pieces {
            chunks.append(#"{"id":"chatcmpl-9x","object":"chat.completion.chunk","created":1733900000,"model":"gpt-4o-mini","choices":[{"index":0,"delta":{"content":\#(json(piece))},"logprobs":null,"finish_reason":null}]}"#)
        }
        chunks.append(#"{"id":"chatcmpl-9x","object":"chat.completion.chunk","created":1733900000,"model":"gpt-4o-mini","choices":[{"index":0,"delta":{},"logprobs":null,"finish_reason":"\#(finishReason)"}]}"#)
        if let usage {
            chunks.append(#"{"id":"chatcmpl-9x","object":"chat.completion.chunk","created":1733900000,"model":"gpt-4o-mini","choices":[],"usage":{"prompt_tokens":\#(usage.prompt),"completion_tokens":\#(usage.completion),"total_tokens":\#(usage.prompt + usage.completion)}}"#)
        }
        // OpenRouter-style keep-alive comment in the middle.
        return ": OPENROUTER PROCESSING\n\n" + chunks.map { "data: \($0)\n\n" }.joined() + "data: [DONE]\n\n"
    }

    private static func json(_ string: String) -> String {
        String(decoding: try! JSONEncoder().encode(string), as: UTF8.self)
    }
}
