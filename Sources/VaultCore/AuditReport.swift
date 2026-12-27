import Foundation

extension Audit {
    public func report() -> String {
        let value = score.map { "\($0) / 100" } ?? "暂无登录账户"
        var lines = ["KongPass · 保险箱安全报告", "生成时间  " + Date().formatted(),
                     "", "密码检查得分  " + value,
                     "通过密码检查  \(passed) / \(total) 个登录账户",
                     "计算方式为未命中弱密码和库内重复密码的账户占比，向下取整。",
                     "忽略提醒不影响得分。其他检查不计分。", "",
                     "检查类别  ·  命中账户数  /  其中已忽略"]
        for finding in Finding.allCases {
            let all = ids(finding,includingIgnored:true).count
            lines.append("\(finding.title)  ·  \(all) / \(all - ids(finding).count)")
        }
        lines += ["", "待检查账户（去重，不含未记录验证码）  \(flagged.count)",
                  "有忽略项的账户  \(ignored.count)", "密码记录日期未知  \(unknown.count)",
                  "已记录可解析的动态验证码配置  \(configured.count)",
                  "", "同一账户可能命中多项。时间按库内密码记录估算，满 365 天提示复核。",
                  "验证码记录不能证明网站是否启用两步验证。网址统计只反映格式，未汇总网络状态。",
                  "未检查外部泄露数据。此评分仅用于整理本机保险箱。"]
        return lines.joined(separator:"\n")
    }
}

public enum WebsiteReview {
    // Only the HTTPS origin is eligible. Never send a saved path, query or fragment.
    public static func root(_ saved: String) -> URL? {
        guard let site = Site(saved,saved:true), let url = URL(string:site.origin + "/"),
              url.port == nil, let host = url.host, let suffix = host.split(separator:".").last,
              suffix.count >= 2, suffix.allSatisfy({ $0.isLetter }),
              !["local","localhost","internal","lan","home","invalid","test","onion"].contains(String(suffix))
        else { return nil }
        return url
    }
    public static func summary(_ status: Int) -> String {
        switch status {
        case 200...299: return "网站首页有响应"
        case 300...399: return "网站请求跳转，未跟随"
        case 401,403: return "网站有响应，需要授权或限制访问"
        case 404,410: return "首页未找到，请核对登录页"
        case 405,501: return "网站不支持本次检查"
        case 500...599: return "服务器暂时异常，请稍后再试"
        default: return "收到响应，请人工核对"
        }
    }
}
