import Foundation

/// `{name}` placeholders usable in URL / text steps. Values are resolved lazily by the runner.
public enum TemplateVariable: String, CaseIterable, Sendable {
    case selection, clipboard, input, result
    case date, time, datetime
    case finderFolder, finderSelection, appName

    public var token: String { "{\(rawValue)}" }

    /// Environment variable name exposed to Shell / AppleScript steps.
    public var envName: String {
        "QP_" + rawValue.unicodeScalars.reduce(into: "") { out, scalar in
            if CharacterSet.uppercaseLetters.contains(scalar) { out += "_" }
            out += String(scalar).uppercased()
        }
    }

    public var label: String {
        switch self {
        case .selection: return "选中文本"
        case .clipboard: return "剪贴板"
        case .input: return "询问输入的结果"
        case .result: return "上一步脚本 / 识别结果"
        case .date: return "日期"
        case .time: return "时间"
        case .datetime: return "日期时间"
        case .finderFolder: return "访达当前文件夹"
        case .finderSelection: return "访达选中路径"
        case .appName: return "前台应用名"
        }
    }

    /// Variables mentioned in `text`, either as `{name}` or as `$QP_NAME`.
    public static func referenced(in text: String) -> [TemplateVariable] {
        allCases.filter { text.contains($0.token) || text.contains($0.envName) }
    }

    public static func expand(_ template: String, values: [TemplateVariable: String], urlEncode: Bool = false) -> String {
        var output = template
        for (variable, value) in values {
            let replacement = urlEncode
                ? (value.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? value)
                : value
            output = output.replacingOccurrences(of: variable.token, with: replacement)
        }
        return output
    }
}

extension CharacterSet {
    /// RFC 3986 unreserved characters: safe inside a query value.
    static let urlQueryValueAllowed: CharacterSet = {
        CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    }()
}
