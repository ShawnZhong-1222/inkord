import Foundation

// MARK: - OpenMinis-Inspired Thinking Level & Reasoning Intensity Engine

/// 6-tier thinking intensity (modeled after OpenMinis: Off / Low / Med / High / XHigh / Max).
enum ThinkingLevel: String, Codable, CaseIterable, Identifiable, Comparable {
    case off = "off"
    case low = "low"
    case medium = "medium"
    case high = "high"
    case xhigh = "xhigh"
    case max = "max"

    var id: String { rawValue }

    var rank: Int {
        switch self {
        case .off: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        case .xhigh: return 4
        case .max: return 5
        }
    }

    static func < (lhs: ThinkingLevel, rhs: ThinkingLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    var label: String {
        switch self {
        case .off: return "关闭"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        case .xhigh: return "极高"
        case .max: return "极限"
        }
    }

    var badgeText: String {
        switch self {
        case .off: return "思考 · 关"
        case .low: return "深度思考 · 低"
        case .medium: return "深度思考 · 中"
        case .high: return "深度思考 · 高"
        case .xhigh: return "深度思考 · 极高"
        case .max: return "深度思考 · 极限"
        }
    }

    var subtitle: String {
        switch self {
        case .off: return "快速直出，不启用额外推理与核验"
        case .low: return "轻度思考，适合日常问答与简单记账"
        case .medium: return "均衡推理，查文档时扩展缩写并核对上下文"
        case .high: return "深度分析，强制追查定义页、多词检索与交叉验证"
        case .xhigh: return "极高强度，多轮工具深挖、对比原文并自检结论"
        case .max: return "极限推理，调用模型最高思考预算并逐条核对页码依据"
        }
    }

    var iconName: String {
        switch self {
        case .off: return "bolt.horizontal"
        case .low: return "lightbulb"
        case .medium: return "brain"
        case .high: return "brain.head.profile"
        case .xhigh: return "sparkles"
        case .max: return "flame.fill"
        }
    }

    /// Standard wire effort token before provider/model clamping.
    var wireEffort: String? {
        switch self {
        case .off: return nil
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        case .xhigh: return "xhigh"
        case .max: return "max"
        }
    }

    /// Multi-round tool call budget scales with thinking intensity so complex datasheet lookups don't stop early.
    var maxToolRounds: Int {
        switch self {
        case .off: return 6
        case .low: return 8
        case .medium: return 10
        case .high: return 14
        case .xhigh: return 18
        case .max: return 20
        }
    }

    /// Parse user input from `/thinking <level>` slash command (English or Chinese).
    static func parse(_ raw: String) -> ThinkingLevel? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch s {
        case "off", "none", "0", "关", "关闭": return .off
        case "low", "1", "低": return .low
        case "med", "medium", "2", "中", "中等": return .medium
        case "high", "3", "高": return .high
        case "xhigh", "4", "极高", "超高": return .xhigh
        case "max", "ultra", "5", "最大", "极限": return .max
        default: return nil
        }
    }
}

// MARK: - Provider Wire Format & Model-Family Clamping (OpenMinis ThinkingWireFormat Pattern)

enum ThinkingWireFormat: Equatable {
    case omitEverything
    /// DeepSeek official `/chat/completions`: `thinking: {"type":"enabled"}` (and optional root `reasoning_effort` on V4/Flash).
    case deepSeekOfficial(supportsEffort: Bool)
    /// Root-level `reasoning_effort: "<tier>"` (OpenAI / Gemini OpenAI-compat / standard relays).
    case rootReasoningEffort(offValue: String?)
    /// Nested `reasoning: {"effort":"<tier>"}` + `include_reasoning: true` (OpenRouter).
    case openRouterNested
    /// Qwen / DashScope root `enable_thinking: Bool`.
    case qwenToggle
}

struct ThinkingWireResolution: Equatable {
    let format: ThinkingWireFormat
    let effectiveLevel: ThinkingLevel
    let clampedEffort: String?
    /// DeepSeek official API requires echoing `reasoning_content` back on assistant tool-call turns.
    let echoReasoningOnToolCalls: Bool
    /// True if sampling `temperature` should be omitted (e.g. DeepSeek thinking / OpenAI o-series).
    let omitTemperature: Bool
    let summaryLabel: String
}

enum ThinkingWireResolver {
    /// Model ceiling matching OpenMinis `ThinkingLevelCatalog` so unsupported effort tiers never cause HTTP 400.
    static func modelMaxTier(provider: AgentProviderMode, modelId: String) -> ThinkingLevel {
        let m = modelId.lowercased().replacingOccurrences(of: ".", with: "-")
        if m.contains("gemini") {
            return .high // Gemini OpenAI-compat supports low / medium / high
        }
        if m.contains("deepseek-v4") || m.contains("deepseek-flash") {
            return .max
        }
        if m.contains("claude-opus-4") || m.contains("claude-opus-5") || m.contains("gpt-5-6") || m.contains("gpt-6") {
            return .max
        }
        if m.contains("gpt-5") || m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4") || m.contains("/o3") || m.contains("/o4") {
            return .xhigh
        }
        if m.contains("mimo") || m.contains("seed-") || m.contains("bytedance-seed") || m.contains("claude-sonnet") {
            return .high
        }
        switch provider {
        case .geminiOpenAI: return .high
        case .deepseekDirect: return .high
        case .customOpenAI: return .high
        }
    }

    /// Snaps an effort string down to the nearest tier accepted by a specific vendor/model family.
    static func clampEffortString(level: ThinkingLevel, provider: AgentProviderMode, modelId: String) -> String? {
        guard level != .off else { return nil }
        let m = modelId.lowercased().replacingOccurrences(of: ".", with: "-")
        let maxTier = modelMaxTier(provider: provider, modelId: modelId)
        let capped = min(level, maxTier)

        // DeepSeek V4 / Flash accept ["low", "high", "max"] — snap medium -> low, xhigh -> high (OpenMinis GH#356)
        if m.contains("deepseek-v4") || m.contains("deepseek-flash") {
            switch capped {
            case .off: return nil
            case .low, .medium: return "low"
            case .high, .xhigh: return "high"
            case .max: return "max"
            }
        }
        return capped.wireEffort
    }

    static func resolve(
        level: ThinkingLevel,
        provider: AgentProviderMode,
        endpointURL: String,
        modelId: String,
        forceOmitWireParams: Bool = false
    ) -> ThinkingWireResolution {
        let m = modelId.lowercased()
        let urlL = endpointURL.lowercased()
        let isDeepSeekModel = provider == .deepseekDirect || m.contains("deepseek")
        let isReasonerModel = m.contains("reasoner") || m.contains("-r1") || m.contains("qwq")
        let isOSeries = m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4") || m.contains("/o3") || m.contains("/o4")
        let echoOnTools = isDeepSeekModel || isReasonerModel

        if forceOmitWireParams {
            return ThinkingWireResolution(
                format: .omitEverything,
                effectiveLevel: level,
                clampedEffort: nil,
                echoReasoningOnToolCalls: echoOnTools,
                omitTemperature: isReasonerModel || isOSeries,
                summaryLabel: level == .off ? "关闭" : "指令深思（已自动兼容当前接口）"
            )
        }

        switch provider {
        case .deepseekDirect:
            let supportsEffort = m.contains("v4") || m.contains("flash")
            let effort = supportsEffort ? clampEffortString(level: level, provider: provider, modelId: modelId) : nil
            let omitTemp = isReasonerModel || level != .off
            let summary: String
            if level == .off {
                summary = isReasonerModel ? "Reasoner 强制推理" : "关闭"
            } else if supportsEffort, let effort {
                summary = "DeepSeek 原生思考 (\(effort))"
            } else {
                summary = "DeepSeek 原生思考 (enabled)"
            }
            return ThinkingWireResolution(
                format: .deepSeekOfficial(supportsEffort: supportsEffort),
                effectiveLevel: level,
                clampedEffort: effort,
                echoReasoningOnToolCalls: true,
                omitTemperature: omitTemp,
                summaryLabel: summary
            )

        case .geminiOpenAI:
            let effort = clampEffortString(level: level, provider: provider, modelId: modelId)
            // Gemini 2.5 Pro requires thinking and rejects "none"; Flash accepts "none"
            let offVal: String? = m.contains("pro") ? nil : "none"
            return ThinkingWireResolution(
                format: .rootReasoningEffort(offValue: offVal),
                effectiveLevel: level,
                clampedEffort: effort,
                echoReasoningOnToolCalls: false,
                omitTemperature: false,
                summaryLabel: level == .off ? "关闭" : "Gemini 思考预算 (\(effort ?? "high"))"
            )

        case .customOpenAI:
            if urlL.contains("openrouter.ai") {
                let effort = clampEffortString(level: level, provider: provider, modelId: modelId)
                return ThinkingWireResolution(
                    format: .openRouterNested,
                    effectiveLevel: level,
                    clampedEffort: effort,
                    echoReasoningOnToolCalls: echoOnTools,
                    omitTemperature: isReasonerModel || isOSeries,
                    summaryLabel: level == .off ? "关闭" : "OpenRouter 推理 (\(effort ?? "medium"))"
                )
            }
            if m.contains("qwen") {
                return ThinkingWireResolution(
                    format: .qwenToggle,
                    effectiveLevel: level,
                    clampedEffort: nil,
                    echoReasoningOnToolCalls: true,
                    omitTemperature: false,
                    summaryLabel: level == .off ? "关闭" : "Qwen 原生思考 (enabled)"
                )
            }
            if m.contains("mistral") || urlL.contains("venice.ai") {
                return ThinkingWireResolution(
                    format: .omitEverything,
                    effectiveLevel: level,
                    clampedEffort: nil,
                    echoReasoningOnToolCalls: false,
                    omitTemperature: false,
                    summaryLabel: level == .off ? "关闭" : "指令深思"
                )
            }
            let effort = clampEffortString(level: level, provider: provider, modelId: modelId)
            return ThinkingWireResolution(
                format: .rootReasoningEffort(offValue: nil),
                effectiveLevel: level,
                clampedEffort: effort,
                echoReasoningOnToolCalls: echoOnTools,
                omitTemperature: isReasonerModel || isOSeries,
                summaryLabel: level == .off ? "关闭" : "推理强度 (\(effort ?? "medium"))"
            )
        }
    }

    /// Applies the resolved thinking parameters into an OpenAI-compatible JSON payload dictionary.
    static func apply(resolution: ThinkingWireResolution, to payload: inout [String: Any], modelId: String) {
        let m = modelId.lowercased()
        let isReasoner = m.contains("reasoner") || m.contains("-r1")

        switch resolution.format {
        case .omitEverything:
            break

        case .deepSeekOfficial(let supportsEffort):
            if resolution.effectiveLevel == .off {
                if supportsEffort {
                    payload["thinking"] = ["type": "disabled"]
                }
            } else {
                // DeepSeek V3.2 / chat supports `thinking: {type: "enabled"}` natively alongside tool calling!
                if !isReasoner {
                    payload["thinking"] = ["type": "enabled"]
                }
                if supportsEffort, let effort = resolution.clampedEffort {
                    payload["reasoning_effort"] = effort
                }
            }

        case .rootReasoningEffort(let offValue):
            if resolution.effectiveLevel == .off {
                if let offValue {
                    payload["reasoning_effort"] = offValue
                }
            } else if let effort = resolution.clampedEffort {
                payload["reasoning_effort"] = effort
            }

        case .openRouterNested:
            if resolution.effectiveLevel != .off, let effort = resolution.clampedEffort {
                payload["reasoning"] = ["effort": effort]
                payload["include_reasoning"] = true
            }

        case .qwenToggle:
            payload["enable_thinking"] = (resolution.effectiveLevel != .off)
        }
    }
}

// MARK: - Effort Rejection Memory (Auto-Downgrade on HTTP 400/422, Inspired by OpenMinis)

final class ThinkingRejectionCache {
    static let shared = ThinkingRejectionCache()
    private var rejectedKeys: Set<String> = []
    private let lock = NSLock()

    func key(endpoint: String, model: String) -> String {
        "\(endpoint.lowercased())::\(model.lowercased())"
    }

    func isRejected(endpoint: String, model: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return rejectedKeys.contains(key(endpoint: endpoint, model: model))
    }

    func markRejected(endpoint: String, model: String) {
        lock.lock()
        rejectedKeys.insert(key(endpoint: endpoint, model: model))
        lock.unlock()
    }

    func reset() {
        lock.lock()
        rejectedKeys.removeAll()
        lock.unlock()
    }

    /// Heuristic detector for gateways returning 400/422 because they don't accept `thinking` / `reasoning_effort` / `reasoning`.
    static func looksLikeThinkingParamError(statusCode: Int, message: String) -> Bool {
        guard statusCode == 400 || statusCode == 422 else { return false }
        let low = message.lowercased()
        let paramHints = ["reasoning", "thinking", "effort", "enable_thinking", "include_reasoning"]
        let errHints = ["unknown", "invalid", "unrecognized", "extra_forbidden", "not supported", "unsupported", "unexpected"]
        let mentionsParam = paramHints.contains(where: { low.contains($0) })
        let mentionsReject = errHints.contains(where: { low.contains($0) })
        return mentionsParam && (mentionsReject || statusCode == 422 || low.contains("field") || low.contains("parameter"))
    }
}

// MARK: - Evidence-First Deep Thinking Prompt Protocol

enum ThinkingPromptBuilder {
    /// Generates intensity-scaled verification rules that specifically prevent jumping to conclusions before reading primary definition pages.
    static func buildInstruction(
        level: ThinkingLevel,
        showThinkingProcess: Bool,
        isNativeReasoningWire: Bool
    ) -> String {
        var lines: [String] = []

        switch level {
        case .off:
            lines.append("【当前思考强度：关闭】保持回答直接简洁；如涉及本地文档或实时信息仍须先查工具，不编造事实。")

        case .low:
            lines.append("【当前思考强度：低】给出清晰结论前快速核对关键数据与页码。")

        case .medium:
            lines.append("""
            【当前思考强度：中（均衡深思）】
            - 查芯片手册 / 技术 PDF 时，不要只搜单一关键词：若全称（如 Global reset）未命中或只命中目录/引用页，主动补充常见缩写与信号名变体（如 GLB_RST、GBLRST、GR、PWRBTN 等）并用 `wiki_outline` 核对章节目录。
            - 区分“引用/来源列表页”与“原始定义页”：在查到原始定义页前不草率下结论；当文档原文与通用常识冲突时，一律以文档原文为准并标明页码。
            """)

        case .high:
            lines.append("""
            【当前思考强度：高（深度研判）】
            - 严格执行「先目录/多词检索 → 再精读原始定义页 → 最后交叉核验」三步法：
              1) 关键词扩展：同时考虑全称、缩写、寄存器字段名与信号名（例如 Global reset / GLB_RST / GBLRST / PWRBTN_GBLRST_DIS）。
              2) 定义页优先：看到“来源列表/交叉引用页”时，必须继续追溯到该术语或机制的原始定义页、表格页或时序图页（表格错位或图示文字直接用 `wiki_read(..., ocr: true)`）。
              3) 文档压倒常识：通用经验只能作为检索线索，绝不能替代文档原文；结论必须列出精确文档名、页码与关键原文依据。
            - 输出最终答案前，先自查是否遗漏了关键定义页或例外条件（如禁用位/Strap/寄存器覆写），若证据不足必须继续调用工具补查！
            """)

        case .xhigh, .max:
            let title = level == .max ? "极限（最高严谨度）" : "极高（深度核验）"
            lines.append("""
            【当前思考强度：\(title)】
            - 你处于最高严谨度深度研究模式，拥有充足的工具调用轮次（最多 \(level.maxToolRounds) 轮），严禁未读到关键原文就匆忙下结论！
            - 必须遵守「原文溯源与反证清单」：
              1) 多路检索：同时使用 `wiki_outline` 定位章节结构 + `wiki_search` 组合全称/缩写/寄存器前缀进行多角度检索，覆盖所有相关文档。
              2) 精读定义页与相邻页：命中某页后，若该页仅为引用列表或上下文不完整，主动向前后翻页（`startPage`/`endPage`）读取完整定义、触发阈值、状态迁移与例外/禁用位；表格与方框图用 `ocr: true` 校验。
              3) 反证自检：回答前先反向质问自己——“我是不是把通用 PC/硬件常识当成了这份文档的规定？有没有哪个关键页还没读到？”——如有疑问，立即继续调工具验证，直到证据闭环。
              4) 结构化交付：结论清晰分点，每条关键结论均附精确页码、原文术语/寄存器名及边界条件；若确实文档未记载，明确列出已检索的关键词与核查过的页码范围。
            """)
        }

        if showThinkingProcess && level != .off && !isNativeReasoningWire {
            let depthHint: String
            switch level {
            case .off: depthHint = ""
            case .low: depthHint = "2~3 句简明要点"
            case .medium: depthHint = "3~5 句分析与检索策略"
            case .high: depthHint = "完整的分步推理、关键词扩展计划与原文核验过程"
            case .xhigh, .max: depthHint = "详尽的多步推理、证据交叉比对与反证自检过程"
            }
            lines.append("输出最终回复前，请先用 `<think>...</think>` 写出你的思考过程（\(depthHint)），随后在 `</think>` 之后输出正式回答。")
        }

        return lines.joined(separator: "\n")
    }
}
