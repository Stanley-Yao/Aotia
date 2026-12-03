import Foundation

final class FixtureProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))!
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data) = try Self.handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class ReplyCancellationProtocol: URLProtocol {
    static var started = false
    static var cancelled = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if request.url!.path == "/v1/chat/completions" { Self.started = true; return }
        let body: [String: Any] = request.url!.path == "/health"
            ? ["status": "ok"] : ["data": [["id": "hy-mt2-1.8b-q4"]]]
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {
        if request.url!.path == "/v1/chat/completions" { Self.cancelled = true }
    }
}

@main
struct HyMTTests {
    static func json(_ object: Any) -> Data { try! JSONSerialization.data(withJSONObject: object) }
    static func requestBody(_ request: URLRequest) -> [String: Any] {
        if let body = request.httpBody { return try! JSONSerialization.jsonObject(with: body) as! [String: Any] }
        let stream = request.httpBodyStream!
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }
    @MainActor static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let model = "hy-mt2-1.8b-1.25bit"
        let expectedTargets = [
            ("en", "英语", "英语"),
            ("zh-Hans", "简体中文", "中文"),
            ("zh-Hant", "繁体中文", "繁体中文"),
            ("ja", "日语", "日语"),
            ("ko", "韩语", "韩语"),
            ("fr", "法语", "法语"),
            ("de", "德语", "德语"),
            ("es", "西班牙语", "西班牙语"),
            ("pt", "葡萄牙语", "葡萄牙语"),
            ("tr", "土耳其语", "土耳其语"),
            ("ru", "俄语", "俄语"),
            ("ar", "阿拉伯语", "阿拉伯语"),
            ("th", "泰语", "泰语"),
            ("it", "意大利语", "意大利语"),
            ("vi", "越南语", "越南语"),
            ("ms", "马来语", "马来语"),
            ("id", "印尼语", "印尼语"),
            ("tl", "菲律宾语", "菲律宾语"),
            ("hi", "印地语", "印地语"),
            ("pl", "波兰语", "波兰语"),
            ("cs", "捷克语", "捷克语"),
            ("nl", "荷兰语", "荷兰语"),
            ("km", "高棉语", "高棉语"),
            ("my", "缅甸语", "缅甸语"),
            ("fa", "波斯语", "波斯语"),
            ("gu", "古吉拉特语", "古吉拉特语"),
            ("ur", "乌尔都语", "乌尔都语"),
            ("te", "泰卢固语", "泰卢固语"),
            ("mr", "马拉地语", "马拉地语"),
            ("he", "希伯来语", "希伯来语"),
            ("bn", "孟加拉语", "孟加拉语"),
            ("ta", "泰米尔语", "泰米尔语"),
            ("uk", "乌克兰语", "乌克兰语"),
        ]
        precondition((TranslationLanguages.automaticSource.code, TranslationLanguages.automaticSource.name) == ("auto", "自动检测"), "Source selection must expose automatic detection")
        precondition(TranslationLanguages.promptName(for: TranslationLanguages.automaticSource.code) == nil, "Automatic detection is a source option, not a target")
        precondition(TranslationLanguages.targets.map { ($0.code, $0.name, TranslationLanguages.promptName(for: $0.code)!) }.elementsEqual(expectedTargets, by: ==), "All 33 language choices must send the verified target name to inference")
        precondition(TranslationLanguages.promptName(for: "zz") == nil, "Unexposed model languages must not be implied to be selectable")

        precondition(expectedTargets.count == 33 && Set(TranslationLanguages.targets.map(\.code)).count == 33, "Menus must expose 33 distinct choices, without counting automatic source as a language")

        for (target, _, promptTargetName) in expectedTargets {
            let instruction = "将以下文本翻译成\(promptTargetName)"
            FixtureProtocol.handler = { request in
                precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key", "Requests must authenticate to the installed local runtime")
                precondition(request.url!.host == "127.0.0.1", "Translation must stay on loopback")
                switch request.url!.path {
                case "/health": return (200, json(["status": "ok"]))
                case "/v1/models": return (200, json(["data": [["id": model, "object": "model"]], "object": "list"]))
                case "/v1/chat/completions":
                    let body = requestBody(request)
                    precondition(body["model"] as? String == model, "Request must name the verified local model")
                    let messages = body["messages"] as! [[String: String]]
                    precondition(messages.count == 1 && messages[0]["role"] == "user", "Official model has no default system prompt")
                    precondition(messages[0]["content"]!.hasPrefix(instruction) && messages[0]["content"]!.hasSuffix("\n\nhello"), "Direction and full source text must reach inference")
                    precondition(body["cache_prompt"] as? Bool == false, "Repeated benchmark inputs must not reuse a prompt KV prefix")
                    precondition(body["max_tokens"] as? Int == 4096, "Long translations need a bounded but sufficient output allowance")
                    return (200, json(["id": "test", "object": "chat.completion", "model": model, "choices": [["index": 0, "finish_reason": "stop", "message": ["role": "assistant", "content": "  实际译文\n"]]], "usage": ["prompt_tokens": 12, "completion_tokens": 4, "total_tokens": 16]]))
                default: fatalError("Unexpected route")
                }
            }
            let engine = HyMTTranslationEngine(targetLanguage: target, session: session, apiKey: "fixture-key")
            try await engine.prepare()
            let output = try await engine.translate("hello")
            precondition(output == "实际译文", "Adapter must return the server output, not a canned translation")
        }
        var unsupportedTargetRequestCount = 0
        FixtureProtocol.handler = { _ in
            unsupportedTargetRequestCount += 1
            return (500, json([:]))
        }
        do {
            try await HyMTTranslationEngine(targetLanguage: "zz", session: session, apiKey: "fixture-key").prepare()
            fatalError("An unsupported target must be rejected")
        } catch {
            precondition((error as? HyMTError) == .unsupportedLanguage, "An unsupported target must produce the language error")
            precondition(unsupportedTargetRequestCount == 0, "Unsupported targets must be rejected before network access")
            print("PASS: rejects unsupported target before network access")
        }
        for scenario in ["unavailable", "wrong-model", "truncated", "empty", "malformed", "http-error", "wrong-completion-model"] {
            var reachedCompletion = false
            FixtureProtocol.handler = { request in
                if scenario == "unavailable" { return (503, json(["error": ["message": "Loading model"]])) }
                if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
                if request.url!.path == "/v1/models" { return (200, json(["data": [["id": scenario == "wrong-model" ? "different-model" : model]]])) }
                reachedCompletion = true
                if scenario == "http-error" { return (500, json(["error": ["message": "Inference failed"]])) }
                if scenario == "malformed" { return (200, Data("invalid JSON".utf8)) }
                return (200, json(["model": scenario == "wrong-completion-model" ? "different-model" : model, "choices": [["index": 0, "finish_reason": scenario == "truncated" ? "length" : "stop", "message": ["role": "assistant", "content": scenario == "empty" ? "  " : "partial"]]]]))
            }
            let engine = HyMTTranslationEngine(session: session, apiKey: "fixture-key")
            do {
                try await engine.prepare()
                _ = try await engine.translate("hello")
                fatalError("\(scenario) must not become a successful translation")
            } catch {
                if scenario == "malformed" {
                    precondition(error is DecodingError, "Malformed completion must reach the completion decoder")
                } else {
                    let expected: HyMTError
                    switch scenario {
                    case "unavailable": expected = .httpStatus(503)
                    case "wrong-model", "wrong-completion-model": expected = .wrongModel
                    case "truncated": expected = .incomplete
                    case "empty": expected = .emptyOutput
                    default: expected = .httpStatus(500)
                    }
                    precondition((error as? HyMTError) == expected, "Failure must match the scenario, not an unrelated preparation error")
                }
                precondition(reachedCompletion == !["unavailable", "wrong-model"].contains(scenario), "Named completion failures must actually exercise completion")
                print("PASS: rejects \(scenario)")
            }
        }
        // Rephrase must preserve the source language and numbers instead of silently translating.
        for (sourceText, reply, failure) in [
            ("I has send the report yesterday. Please checking it when you have time.", "I sent the report yesterday. Please check it when you have time.", false),
            ("这个方案还是可以的，但是预算不能超过5000元。", "这个方案可行，但预算不能超过5000元。", false),
            ("这个方案还是可以的，但是预算不能超过5000元。", "The plan is acceptable, but the budget cannot exceed 5000 yuan.", true),
            ("这个方案还是可以的，但是预算不能超过5000元。", "这个方案可行，但预算不能超过6000元。", true),
            ("这个方案还是可以的，但是预算不能超过5000元。", "这个方案可行，但预算超过5000元。", true),
            ("The budget must stay below 5000.", "The budget should stay below 5000.", true),
        ] {
            FixtureProtocol.handler = { request in
                if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
                if request.url!.path == "/v1/models" { return (200, json(["data": [["id": model]]])) }
                let body = requestBody(request)
                let prompt = (body["messages"] as! [[String: String]])[0]["content"]!
                precondition(prompt.contains(sourceText), "Polishing must retain the full original text")
                precondition(prompt.contains("不要翻译") || prompt.contains("Do not translate"), "Polishing must explicitly prohibit translation")
                return (200, json(["model": model, "choices": [["finish_reason": "stop", "message": ["content": reply]]]]))
            }
            let engine = HyMTTranslationEngine(session: session, apiKey: "fixture-key")
            try await engine.prepare()
            do {
                let output = try await engine.rephrase(sourceText)
                precondition(!failure && output == reply, "Changed language or numbers must never be accepted as successful polishing")
            } catch {
                precondition(failure && (error as? HyMTError) == .unsafeRephrase, "Rephrase safety failure must be explicit")
            }
        }
        for (sourceText, reply, expected) in [
            ("看看我 email，NEWA 需要这么高价格的网络吗？住宅的网络可以商用吗？就是我家的这种 60 块一个月的光纤", "看看我的電子郵件，NEWA 是否需要如此高價的網絡服務？住宅用的網絡是否可以商業使用？就是我家的這種每月 60 元的光纖設備。", "看看我的电子邮件，NEWA 是否需要如此高价的网络服务？住宅用的网络是否可以商业使用？就是我家的这种每月 60 元的光纤设备。"),
            ("這個方案可行，但預算不能超過5000元。", "这个方案可行，但预算不能超过5000元。", "這個方案可行，但預算不能超過5000元。"),
        ] {
            FixtureProtocol.handler = { request in
                if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
                if request.url!.path == "/v1/models" { return (200, json(["data": [["id": model]]])) }
                return (200, json(["model": model, "choices": [["finish_reason": "stop", "message": ["content": reply]]]]))
            }
            let engine = HyMTTranslationEngine(session: session, apiKey: "fixture-key")
            try await engine.prepare()
            let output = try await engine.rephrase(sourceText)
            precondition(output == expected, "Rephrase must preserve the original Chinese script even when the model switches it; preserve Latin names and numbers")
        }
        for (style, instruction) in [(RephraseStyle.proofreading, "minimal changes"), (.casual, "conversational"), (.formal, "professional")] {
            for reply in ["Could you send the report by Friday?", "请在周五前发送报告。"] {
                FixtureProtocol.handler = { request in
                    if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
                    if request.url!.path == "/v1/models" { return (200, json(["data": [["id": model]]])) }
                    let body = requestBody(request)
                    let prompt = (body["messages"] as! [[String: String]])[0]["content"]!
                    precondition(prompt.contains(instruction), "Each selected mode must request its intended editing strength, not the same generic rewrite")
                    precondition(prompt.contains("Do not translate or add facts"), "Changing tone must not relax language or factual constraints")
                    return (200, json(["model": model, "choices": [["finish_reason": "stop", "message": ["content": reply]]]]))
                }
                let engine = HyMTTranslationEngine(session: session, apiKey: "fixture-key")
                try await engine.prepare()
                do {
                    let output = try await engine.rephrase("Could you send the report by Friday?", style: style)
                    precondition(output == reply && reply.hasPrefix("Could"), "Tone choices must not allow an unwanted translation")
                } catch {
                    precondition(reply.hasPrefix("请") && (error as? HyMTError) == .unsafeRephrase, "Every tone must retain language protection")
                }
            }
        }
        FixtureProtocol.handler = { request in
            if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
            if request.url!.path == "/v1/models" { return (200, json(["data": [["id": model]]])) }
            return (200, json(["model": model, "choices": [["finish_reason": "stop", "message": ["content": "The budget must remain below 5,000."]]]]))
        }
        let formattedNumberEngine = HyMTTranslationEngine(session: session, apiKey: "fixture-key")
        try await formattedNumberEngine.prepare()
        let formattedOutput = try await formattedNumberEngine.rephrase("The budget must remain below 5000.", style: .formal)
        precondition(formattedOutput.contains("5,000"), "Formal number formatting must not be confused with a change to the numeric fact")
        let q4 = "hy-mt2-1.8b-q4"
        var replyCalls = 0
        FixtureProtocol.handler = { request in
            replyCalls += 1
            if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
            if request.url!.path == "/v1/models" { return (200, json(["data": [["id": q4]]])) }
            let body = requestBody(request)
            let prompt = (body["messages"] as! [[String: String]])[0]["content"]!
            precondition(prompt.contains("Can you bring me coffee?") && prompt.contains("让他滚"), "Reply needs both the incoming message and the user's distinct intent")
            precondition(prompt.contains("英语") && prompt.contains("拒绝") && prompt.contains("不能编造"), "Reply must target the chosen language while explicitly preserving refusal and avoiding invented facts")
            precondition(body["max_tokens"] as? Int == 512, "Reply drafts must have a short bounded output, not long translation output")
            return (200, json(["model": q4, "choices": [["finish_reason": "stop", "message": ["content": "Sorry, I cannot help with that. Please arrange it yourself."]]]]))
        }
        do {
            _ = try await HyMTTranslationEngine(session: session, apiKey: "fixture-key").reply(to: "Can you bring me coffee?", intent: "让他滚")
            fatalError("The compact model failed real intent probes and must not be used for Reply")
        } catch { precondition(error as? HyMTError == .replyModel && replyCalls == 0) }
        let replyEngine = HyMTTranslationEngine(targetLanguage: "en", session: session, apiKey: "fixture-key", modelID: q4)
        try await replyEngine.prepare()
        let beforeEmpty = replyCalls
        do { _ = try await replyEngine.reply(to: "Can you bring me coffee?", intent: "   "); fatalError("An empty intent must not invent a response") }
        catch { precondition(error as? HyMTError == .replyInput && replyCalls == beforeEmpty) }
        let draft = try await replyEngine.reply(to: "Can you bring me coffee?", intent: "让他滚")
        precondition(draft.contains("cannot"), "Return the actual generated draft, not the incoming message")
        FixtureProtocol.handler = { request in
            return (200, json(["model": q4, "choices": [["finish_reason": "stop", "message": ["content": "对不起，我不能帮忙。"]]]]))
        }
        do { _ = try await replyEngine.reply(to: "Can you bring me coffee?", intent: "让他滚"); fatalError("Wrong-language reply cannot appear successful") }
        catch { precondition(error as? HyMTError == .replyLanguage) }
        FixtureProtocol.handler = { request in
            if request.url!.path == "/health" { return (200, json(["status": "ok"])) }
            if request.url!.path == "/v1/models" { return (200, json(["data": [["id": q4]]])) }
            return (200, json(["model": q4, "choices": [["finish_reason": "stop", "message": ["content": "Sorry, I cannot help with that request."]]]]))
        }
        let frenchReply = HyMTTranslationEngine(targetLanguage: "fr", session: session, apiKey: "fixture-key", modelID: q4)
        try await frenchReply.prepare()
        do { _ = try await frenchReply.reply(to: "Can you bring me coffee?", intent: "不愿意"); fatalError("French target cannot accept an English draft") }
        catch { precondition(error as? HyMTError == .replyLanguage) }
        let cancellationConfig = URLSessionConfiguration.ephemeral
        cancellationConfig.protocolClasses = [ReplyCancellationProtocol.self]
        let cancellationSession = URLSession(configuration: cancellationConfig)
        defer { cancellationSession.invalidateAndCancel() }
        let cancellationEngine = HyMTTranslationEngine(targetLanguage: "en", session: cancellationSession, apiKey: "fixture-key", modelID: q4)
        try await cancellationEngine.prepare()
        let cancelledReply = Task { @MainActor in try await cancellationEngine.reply(to: "Can you bring me coffee?", intent: "不愿意") }
        let deadline = Date().addingTimeInterval(3)
        while !ReplyCancellationProtocol.started, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        precondition(ReplyCancellationProtocol.started, "Cancellation must exercise an in-flight reply, not a task that never started")
        cancelledReply.cancel()
        do { _ = try await cancelledReply.value; fatalError("A dismissed reply must not become a completed draft") }
        catch { precondition((error as? URLError)?.code == .cancelled || error is CancellationError) }
        precondition(ReplyCancellationProtocol.cancelled, "Cancelling the view's generation task must cancel its local inference request")
        print("PASS: in-flight reply cancellation prevents success and stops the transport")
        print("PASS: Reply requires verified Q4, separate context/intent, nonempty intent, target language and bounded actual draft")
        print("PASS: three editing modes request distinct styles and retain language protection")
        print("PASS: simplified and traditional Chinese follow the original script")
        print("PASS: rephrase preserves original language and rejects changed numeric facts")
        print("PASS: Hy-MT2 catalog, target prompts, transport, local model verification, cache isolation, real output and failure handling")
    }
}
