import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - 5. Kitchen Shopping List Builder, Standard Recipe Template & Image Processor

enum KitchenRecipeTemplate {
    static let standardMarkdown: String = """
    ## 基本信息
    - 分类：家常菜 / 炒菜
    - 份量：1~2 人份
    - 耗时：约 15 分钟

    ## 食材
    | 食材 | 用量 | 备注 |
    | --- | --- | --- |
    | 主料 | 适量 | 洗净切配 |
    | 辅料 | 适量 | 备用 |

    ## 调味料
    | 调味料 | 用量 | 备注 |
    | --- | --- | --- |
    | 生抽 | 1 勺 | 提鲜调味 |
    | 盐 | 适量 | 出锅前调味 |
    | 食用油 | 适量 | 炒制用 |

    ## 制作步骤
    1. **准备食材：** 主料与辅料洗净切配备用。
    2. **炒香配料：** 起锅热油，下入蒜片/配料炒出香味。
    3. **烹制主料：** 下入主料翻炒至熟透，按顺序加入调味料。
    4. **收汁出锅：** 翻炒均匀后盛出装盘。

    ## 关键技巧
    - 火候与调味关键点写在这里。
    """

    static let promptRuleBlock: String = """
    【墨序小厨房通用食谱模版（写/改食谱时必须严格遵循）】
    1. `ingredients` 参数只放主辅食材（顿号分隔，如 `土豆2个、尖椒3根、猪肉末200g、大蒜3瓣`），方便一键生成买菜清单；调味料放在 `recipe` 表格中。
    2. `recipe` 参数必须严格按以下 5 个固定二级标题与表格格式输出，不可随意更改结构或漏掉模块：
    ## 基本信息
    - 分类：<主分类 / 细分>
    - 份量：<如 1~2 人份>
    - 耗时：<如 约 15 分钟>

    ## 食材
    | 食材 | 用量 | 备注 |
    | --- | --- | --- |
    | 食材名 | 用量 | 处理方式 |

    ## 调味料
    | 调味料 | 用量 | 备注 |
    | --- | --- | --- |
    | 调味料名 | 用量 | 用途 |

    ## 制作步骤
    1. **步骤小标题：** 具体做法说明。
    2. **步骤小标题：** 具体做法说明。

    ## 关键技巧
    - 核心火候/调味/避坑要点。
    """
}

enum KitchenImageProcessor {
    static func inspect(_ data: Data) -> (width: Int, height: Int, sizeKB: Double, orientation: String)? {
        guard let img = UIImage(data: data) else { return nil }
        let w = Int(img.size.width * img.scale)
        let h = Int(img.size.height * img.scale)
        let kb = Double(data.count) / 1024.0
        let orient: String
        if abs(w - h) <= max(w, h) / 12 { orient = "方形" }
        else if w > h { orient = "横图" }
        else { orient = "竖图" }
        return (w, h, kb, orient)
    }

    /// Compress raw image bytes into a clean 480px JPEG Base64 suitable for Kitchen dish covers (optional center square crop).
    static func compressForDishCover(_ data: Data, cropSquare: Bool = false, maxSide: CGFloat = 480, quality: CGFloat = 0.78) -> String? {
        guard let rawImg = UIImage(data: data) else { return nil }
        var sourceImg = rawImg
        if cropSquare {
            let side = min(rawImg.size.width, rawImg.size.height)
            let origin = CGPoint(
                x: (rawImg.size.width - side) / 2.0,
                y: (rawImg.size.height - side) / 2.0
            )
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            sourceImg = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
                rawImg.draw(at: CGPoint(x: -origin.x, y: -origin.y))
            }
        }
        let scale = min(1.0, maxSide / max(sourceImg.size.width, sourceImg.size.height))
        let sz = CGSize(width: max(1, sourceImg.size.width * scale), height: max(1, sourceImg.size.height * scale))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let rendered = UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in
            sourceImg.draw(in: CGRect(origin: .zero, size: sz))
        }
        return rendered.jpegData(compressionQuality: quality)?.base64EncodedString()
    }

    /// Compress raw image bytes into a crisp <=1440px JPEG for Wiki image storage.
    static func compressForWiki(_ data: Data, maxSide: CGFloat = 1440, quality: CGFloat = 0.82) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let scale = min(1.0, maxSide / max(img.size.width, img.size.height))
        let sz = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let rendered = UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: sz))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}

enum KitchenShoppingListBuilder {
    static func buildGroceryItems(from dishes: [LocalKitchenDish]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let seps = CharacterSet(charactersIn: "、，,;；\n")
        for dish in dishes {
            let parts = dish.ingredients.components(separatedBy: seps)
            for raw in parts {
                let item = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !item.isEmpty else { continue }
                let key = item.lowercased()
                if !seen.contains(key) {
                    seen.insert(key)
                    result.append(item)
                }
            }
        }
        return result
    }
}
