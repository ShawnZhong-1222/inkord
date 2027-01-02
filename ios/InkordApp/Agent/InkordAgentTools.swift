import Combine
import EventKit
import Foundation
import Security
import SwiftUI
import UIKit

// MARK: - Tool Schema Registry (19 Local-First + Document Intelligence + Web Tools)

enum InkordAgentTools {
    static let readOnlyTools: Set<String> = [
        "web_search", "web_fetch", "get_today_overview", "ledger_query",
        "reminders_list", "reminder_send_family", "reminder_family_status", "calendar_list_events", "calendar_list_marks",
        "wiki_list", "wiki_search", "wiki_outline", "wiki_read", "navigate_app",
        "memory_save", "memory_delete", "memory_recall",
        "kitchen_list_dishes", "image_inspect_attached"
    ]

    static let destructiveTools: Set<String> = ["ledger_delete", "wiki_delete", "kitchen_delete_dish"]

    static func displayTitle(for name: String) -> String {
        switch name {
        case "web_search": return "联网搜索"
        case "web_fetch": return "抓取网页正文"
        case "get_today_overview": return "查看今日总览"
        case "ledger_query": return "查询账单与预算"
        case "ledger_add": return "记录一笔账单"
        case "ledger_delete": return "删除账单"
        case "reminders_list": return "查看系统提醒"
        case "reminder_add": return "新建系统提醒"
        case "reminder_send_family": return "准备互发提醒"
        case "reminder_family_status": return "查看家庭提醒状态"
        case "calendar_list_events": return "查询系统日历"
        case "calendar_add_event": return "新建系统日历日程"
        case "calendar_list_marks": return "查询墨序行事历与排班"
        case "calendar_import_batch": return "批量导入日历行程/行事历"
        case "planner_add": return "新增今日待办/日程"
        case "wiki_list": return "列出本地知识库"
        case "wiki_search": return "搜索本地知识库"
        case "wiki_outline": return "查看 PDF 目录大纲"
        case "wiki_read": return "阅读/OCR 本地文档"
        case "wiki_write": return "新建/编辑本地笔记"
        case "wiki_update_meta": return "整理/批注本地文档"
        case "wiki_delete": return "删除本地文档"
        case "navigate_app": return "跳转 App 页面"
        case "memory_save": return "记住长期偏好"
        case "memory_delete": return "忘记偏好记录"
        case "memory_recall": return "回忆历史记忆与纪要"
        case "kitchen_list_dishes": return "查看小厨房菜单"
        case "kitchen_upsert_dish": return "编辑/新增小厨房菜谱"
        case "kitchen_delete_dish": return "删除小厨房菜品"
        case "kitchen_add_grocery": return "生成买菜清单到提醒"
        case "image_inspect_attached": return "检查附带图片信息"
        case "image_attach_to_kitchen": return "设置小厨房菜品图片"
        case "image_save_to_wiki": return "保存图片到知识库"
        default: return name
        }
    }

    static var openAIToolsSchema: [[String: Any]] {
        [
            tool("web_search", "联网搜索最新资讯、技术文档、芯片资料、天气、价格与教程（返回网页标题、摘要与链接）", [
                "query": prop("string", "搜索关键词，尽量简洁精准"),
                "limit": prop("integer", "可选，返回条数 1~8，默认 5")
            ], required: ["query"]),
            tool("web_fetch", "抓取并阅读指定 HTTPS 网页的完整正文文本（可配合 web_search 深入查看技术文章或在线文档内容）", [
                "url": prop("string", "完整的 https:// 网页地址")
            ], required: ["url"]),
            tool("get_today_overview", "获取今天日期、待办日程、本月支出预算、净资产、未完成提醒与本地知识库概况", [:]),
            tool("ledger_query", "按月份、分类或关键词查询本机记账流水、月度收支、预算剩余及各账户余额", [
                "month": prop("string", "可选，月份 YYYY-MM，默认当前月"),
                "keyword": prop("string", "可选，按分类/备注/账户筛选")
            ]),
            tool("ledger_add", "在墨序本地账本中记录一笔支出、收入或转账，并自动更新账户余额", [
                "kind": prop("string", "expense(支出) | income(收入) | transfer(转账)"),
                "amount": prop("number", "金额（元，必须大于0）"),
                "category": prop("string", "分类名，如 餐饮/交通/生活/住房/娱乐/工资"),
                "account": prop("string", "账户名，如 微信/支付宝/银行卡/现金/信用卡"),
                "toAccount": prop("string", "仅转账时填转入账户名"),
                "day": prop("string", "可选，日期 YYYY-MM-DD，默认今天"),
                "note": prop("string", "可选，备注说明")
            ], required: ["kind", "amount"]),
            tool("ledger_delete", "按账单 ID 删除一笔账单并自动回退账户余额", [
                "id": prop("string", "账单 ID")
            ], required: ["id"]),
            tool("reminders_list", "查看统一的「提醒事项」列表（含日期、具体时间与循环周期）", [
                "onlyOpen": prop("boolean", "可选，true 仅看未完成，默认 true")
            ]),
            tool("reminder_send_family", "仅在用户明确要求给家庭成员发提醒时调用。准备独立家庭提醒确认页，用户点击发送后才发送，不修改私人提醒列表。", [
                "recipient": prop("string", "家庭成员姓名；仅有一个其他成员时可省略"),
                "title": prop("string", "要发给对方的简短提醒标题"),
                "note": prop("string", "可选备注"),
                "dueDate": prop("string", "可选日期 YYYY-MM-DD"),
                "dueTime": prop("string", "可选时间 HH:mm，需有日期")
            ], required: ["title"]),
            tool("reminder_family_status", "查看本人发给家庭成员或收到的提醒及对方是否完成，不读取任何其他人的私人待办", [:]),
            tool("reminder_add", "新建一条提醒事项（已合并旧今日待办/日程），支持设置日期、具体时间（到点推送通知）与每 N 天循环重复（如每 3 天、每 7 天）", [
                "title": prop("string", "提醒标题"),
                "listName": prop("string", "可选，清单名，默认 提醒事项"),
                "dueDate": prop("string", "可选，截止日期 YYYY-MM-DD，默认今天"),
                "dueTime": prop("string", "可选，具体提醒时间 HH:mm（如 14:30），填了会自动排本机定时通知"),
                "repeatEveryDays": prop("integer", "可选，循环周期天数（如 1=每天，3=每3天，7=每7天，0=不重复）")
            ], required: ["title"]),
            tool("calendar_list_events", "读取 iPhone 系统「日历」未来几天的日程事件", [
                "days": prop("integer", "查询未来天数（1~14，默认 7）")
            ]),
            tool("calendar_add_event", "向 iPhone 系统「日历」创建一条原生日程（支持系统提醒与 Apple Watch）", [
                "title": prop("string", "日程标题"),
                "date": prop("string", "日期 YYYY-MM-DD"),
                "time": prop("string", "开始时间 HH:mm"),
                "durationMin": prop("integer", "持续分钟数，默认 60"),
                "notes": prop("string", "可选备注")
            ], required: ["title", "date", "time"]),
            tool("calendar_list_marks", "查询墨序日历中已导入的公司行事历、法定节假日、调休补休、周六调班上班与重要行程标记", [
                "month": prop("string", "可选，月份 YYYY-MM，如 2027-02；留空返回全部"),
                "kind": prop("string", "可选筛选类型：holiday(法定休假) | off(调休/补休) | workday(调班上班) | event(重要行程)")
            ]),
            tool("calendar_import_batch", "批量导入公司行事历、放假调班安排或行程到墨序日历与桌面月历小组件（自动去重，支持传 events 数组或 JSON/CSV/ICS 原文 rawText）", [
                "source": prop("string", "行程来源名称，如 2027上半年公司行事历"),
                "replaceSource": prop("boolean", "可选，true 时先清空同来源旧记录再写入，默认 false"),
                "rawText": prop("string", "可选，直接传入 JSON/CSV/ICS 文本由系统解析导入"),
                "events": [
                    "type": "array",
                    "description": "可选，结构化日程数组，每项包含 date(YYYY-MM-DD), title, kind(holiday|off|workday|event), badge(休|班|工|行), note",
                    "items": [
                        "type": "object",
                        "properties": [
                            "date": prop("string", "日期 YYYY-MM-DD"),
                            "title": prop("string", "名称，如 除夕 / 调班正常上班 / 出差"),
                            "kind": prop("string", "holiday | off | workday | event"),
                            "badge": prop("string", "1~2字角标：休 / 班 / 工 / 差 / 行"),
                            "note": prop("string", "可选补充说明，如 与 2027/1/9 调班")
                        ] as [String: Any],
                        "required": ["date", "title"]
                    ] as [String: Any]
                ] as [String: Any]
            ]),
            tool("wiki_list", "列出本机知识库中的所有文档（支持 Markdown、TXT、PDF、Word、Excel、PPT、图片、ZIP 等）", [
                "folder": prop("string", "可选，按文件夹筛选")
            ]),
            tool("wiki_search", "在墨序本地知识库中全文检索（支持 Markdown、TXT、Word、Excel、PPT 及几百页 PDF 全文所有页面，自动兼容空格/换行/下划线/短横线词组匹配，如 Global reset 或 GLOBAL_RST）", [
                "q": prop("string", "搜索关键词或短语，如 Global reset"),
                "folder": prop("string", "可选，仅在指定文件夹内搜索，如 CPU 或 CPLD")
            ], required: ["q"]),
            tool("wiki_outline", "读取指定 PDF 的完整章节目录（书签大纲）及对应页码，适合几百页硬件手册快速定位章节或做跨文档总结", [
                "id": prop("string", "文档 ID 或标题"),
                "filter": prop("string", "可选，按关键词筛选目录项，如 reset 或 power"),
                "password": prop("string", "可选，若 PDF 加密受保护则传入解锁密码")
            ], required: ["id"]),
            tool("wiki_read", "按文档 ID 或标题读取本地文档正文：支持 Markdown/TXT、Word(.docx 含表格)、Excel(.xlsx 工作表)、PPT(.pptx 幻灯片)、ZIP 目录、图片(自动 Apple Vision OCR)，以及 PDF 按页读取、全文搜索、扫描件自动 OCR、表格版面还原(ocr=true)与加密 PDF 密码解锁", [
                "id": prop("string", "文档 ID 或标题"),
                "query": prop("string", "可选，在指定 PDF 全文所有页面中搜索该关键词并返回命中页码与上下文"),
                "startPage": prop("integer", "可选，读取 PDF 起始页码（从 1 开始）"),
                "endPage": prop("integer", "可选，读取 PDF 结束页码（含）"),
                "ocr": prop("boolean", "可选，设为 true 时对 PDF 指定页（最多连扫 3 页）运行 Apple Vision 版面 OCR，可精准还原表格行列与图表文字，并读取扫描版 PDF"),
                "password": prop("string", "可选，若 PDF 已加密受保护，传入密码解锁读取")
            ], required: ["id"]),
            tool("wiki_write", "在本地知识库中新建或更新一篇 Markdown 笔记（也常用于把多份 PDF/Office 文档的交叉总结整理成新笔记保存）", [
                "id": prop("string", "可选，填写已有笔记 ID 时覆盖更新；留空则新建"),
                "title": prop("string", "笔记标题"),
                "folder": prop("string", "可选，文件夹名，默认 日常"),
                "tags": prop("string", "可选，逗号分隔标签，如 读书,灵感"),
                "content": prop("string", "Markdown 正文内容")
            ], required: ["title", "content"]),
            tool("wiki_update_meta", "整理或批注知识库中任意文档（含 PDF/Word/Excel/PPT/图片/笔记）：修改标题、移动文件夹、更新标签，或向文档附加阅读批注/摘要（不破坏原始文件）", [
                "id": prop("string", "文档 ID 或标题"),
                "title": prop("string", "可选，新标题"),
                "folder": prop("string", "可选，移动到目标文件夹"),
                "tags": prop("string", "可选，逗号分隔的新标签列表"),
                "appendNote": prop("string", "可选，追加到该文档备注/摘要区的新批注内容")
            ], required: ["id"]),
            tool("wiki_delete", "按文档 ID 删除本机知识库中的一篇笔记或文档", [
                "id": prop("string", "文档 ID")
            ], required: ["id"]),
            tool("navigate_app", "打开墨序工作室指定原生功能房间，不改变业务数据", [
                "target": prop("string", "today | reminders | calendar | ledger | wiki | kitchen | account | settings | ai")
            ], required: ["target"]),
            tool("memory_save", "当用户明确表达长期偏好、档案、项目进展、人际习惯或固定规则时，写入 L3 长期记忆档案（支持 replaces 自动覆盖旧冲突记忆）", [
                "category": prop("string", "档案 | 偏好 | 项目 | 人际 | 规则 | 记账 | 饮食 | 习惯 | 备忘"),
                "content": prop("string", "简洁清晰的一句话长期记忆"),
                "replaces": prop("string", "可选，若新记忆替代旧偏好，填旧记忆关键词自动替换")
            ], required: ["content"]),
            tool("memory_delete", "按关键词或 ID 删除一条已失效的长期记忆", [
                "keyword": prop("string", "要删除的记忆关键词或 ID")
            ], required: ["keyword"]),
            tool("memory_recall", "按关键词深度回忆历史对话片段、L2 情景纪要卡与 L3 长期档案（用户提及“之前/上周/以前聊过”的内容时务必调用）", [
                "query": prop("string", "要回忆的主题、人名、项目或关键词（必填）"),
                "limit": prop("integer", "可选，返回条数上限 1~10，默认 5")
            ], required: ["query"]),
            tool("kitchen_list_dishes", "查看「小厨房」完整菜单（含每道菜的 ID、菜名、分类、所需食材、完整食谱、是否收藏、是否有实拍图）以及今日餐单与心愿菜", [
                "category": prop("string", "可选，按分类筛选（如 家常菜/荤菜/素菜/汤羹/主食/甜品饮品/夜宵）"),
                "keyword": prop("string", "可选，按菜名或食材关键词筛选")
            ]),
            tool("kitchen_upsert_dish", "直接向「小厨房」菜单新增一道菜，或修改已有菜品的菜名、分类、所需食材、完整食谱与实拍封面图（按 id 或同名匹配更新，自动同步给家人）。若用户附带了菜品照片，直接传 useAttachedPhoto=true 即可一步设为封面图！", [
                "id": prop("string", "可选，已有菜品 ID；留空时若存在同名菜品则更新该菜，否则新建"),
                "name": prop("string", "菜名（必填）"),
                "category": prop("string", "分类：家常菜 | 荤菜 | 素菜 | 汤羹 | 主食 | 甜品饮品 | 夜宵，默认 家常菜"),
                "ingredients": prop("string", "所需主辅食材清单，用顿号分隔（如：土豆2个、尖椒3根、猪肉末200g、大蒜3瓣），方便生成买菜清单"),
                "recipe": prop("string", "必须严格遵循「墨序小厨房通用食谱模版」（含 ## 基本信息、## 食材 表格、## 调味料 表格、## 制作步骤 编号加粗、## 关键技巧）"),
                "favorite": prop("boolean", "可选，是否加入收藏"),
                "useAttachedPhoto": prop("boolean", "可选，设为 true 时直接将当前对话中用户附带的最新图片压缩设为该菜品的实拍封面图（无需视觉模型也能执行！）"),
                "imageUrl": prop("string", "可选，HTTPS 图片链接，自动下载压缩设为封面图"),
                "clearPhoto": prop("boolean", "可选，设为 true 时清除该菜品的封面图")
            ], required: ["name"]),
            tool("kitchen_delete_dish", "按菜品 ID 或菜名从「小厨房」菜单删除一道菜", [
                "id": prop("string", "菜品 ID 或精确菜名")
            ], required: ["id"]),
            tool("kitchen_add_grocery", "根据小厨房中的菜名或自定义食材列表，自动去重并一键写入「提醒事项 → 采购清单」", [
                "dishNames": prop("string", "可选，逗号/顿号分隔的菜名，自动汇总这些菜所需食材"),
                "items": prop("string", "可选，直接补充的食材项，用逗号/顿号分隔")
            ]),
            tool("image_inspect_attached", "查看当前对话中用户最新附带图片的尺寸、方向、大小，并运行本机 Apple Vision OCR 提取图中文字", [:]),
            tool("image_attach_to_kitchen", "操作小厨房菜品封面图：将当前对话附带图片、知识库图片或 HTTPS 网络图片设为指定菜品的实拍封面图（支持居中方形裁剪或清除封面，并实时同步给家人）", [
                "dishIdOrName": prop("string", "目标菜品的 ID 或精确菜名（必填）"),
                "source": prop("string", "图片来源：attached（当前对话最新附带图，默认）| wiki（知识库图片）| url（HTTPS链接）| clear（清除封面）"),
                "wikiId": prop("string", "当 source=wiki 时，填写知识库图片的 ID 或标题"),
                "imageUrl": prop("string", "当 source=url 时，填写 HTTPS 图片链接"),
                "cropSquare": prop("boolean", "可选，true 时自动居中裁剪为 1:1 方形封面，默认 false")
            ], required: ["dishIdOrName"]),
            tool("image_save_to_wiki", "将当前对话中用户附带的最新图片（或 HTTPS 图片链接）直接保存到「本地知识库」作为永久图片文档", [
                "title": prop("string", "图片文档标题（必填）"),
                "folder": prop("string", "可选，知识库文件夹，默认 图片资料"),
                "tags": prop("string", "可选，逗号分隔标签，如 菜谱,截图,资料"),
                "note": prop("string", "可选，附带的文字说明或备注"),
                "imageUrl": prop("string", "可选，若不存当前对话附带图，可传 HTTPS 图片链接下载存入")
            ], required: ["title"]),
            // Open Minis Alignment Tools (Skills, JS Browser, Native OS Bridges)
            tool("skill_list", "列出墨序本机已安装的所有 SKILL.md 技能包及其启用状态、触发词", [:]),
            tool("skill_read", "读取指定 SKILL.md 技能包的完整指令正文", [
                "nameOrId": prop("string", "技能名称或 ID")
            ], required: ["nameOrId"]),
            tool("skill_save", "新建或更新一个 SKILL.md 技能包（持久化保存，可供后续对话长期复用）", [
                "name": prop("string", "技能名称（必填）"),
                "description": prop("string", "技能一句话描述"),
                "triggers": prop("string", "可选，逗号分隔触发关键词"),
                "body": prop("string", "技能 Markdown 执行规则正文（必填）"),
                "enabled": prop("boolean", "是否启用，默认 true")
            ], required: ["name", "body"]),
            tool("skill_toggle", "启用或停用指定 SKILL.md 技能包", [
                "nameOrId": prop("string", "技能名称或 ID"),
                "enabled": prop("boolean", "true 启用 / false 停用")
            ], required: ["nameOrId", "enabled"]),
            tool("browser_visit", "使用内置真实 WebView 浏览器打开动态网页（支持 JS 渲染），提取渲染后的标题、正文与页面链接，可选执行只读 JS 表达式", [
                "url": prop("string", "目标网页 http/https 链接（必填）"),
                "waitSeconds": prop("number", "可选，等待 JS 渲染秒数（0.5~5，默认 1.5）"),
                "evalJS": prop("string", "可选，页面加载后执行的只读 JS 表达式")
            ], required: ["url"]),
            tool("clipboard_read", "读取 iPhone 当前系统剪贴板中的文本内容", [:]),
            tool("clipboard_write", "将指定文本写入 iPhone 系统剪贴板方便用户粘贴", [
                "text": prop("string", "要复制到剪贴板的文本")
            ], required: ["text"]),
            tool("contacts_search", "按姓名关键词搜索 iPhone 通讯录联系人（电话、邮箱、公司）", [
                "query": prop("string", "联系人姓名关键词")
            ], required: ["query"]),
            tool("shortcut_run", "唤起并运行指定名称的 iPhone 快捷指令（Shortcuts）", [
                "name": prop("string", "快捷指令名称（必填）"),
                "inputText": prop("string", "可选，传入快捷指令的文本参数")
            ], required: ["name"]),
            tool("device_status", "读取当前 iPhone 设备电量、充电状态、系统版本与本地时区时间", [:])
        ]
    }

    private static func prop(_ type: String, _ desc: String) -> [String: Any] {
        ["type": type, "description": desc]
    }

    private static func tool(_ name: String, _ desc: String, _ props: [String: Any], required: [String] = []) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": desc,
                "parameters": [
                    "type": "object",
                    "properties": props,
                    "required": required
                ]
            ]
        ]
    }
}
