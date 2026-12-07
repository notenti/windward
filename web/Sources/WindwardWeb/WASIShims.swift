// What the engine uses from Foundation that the web build doesn't have: background queues (WebAssembly here has
// no threads, so queued work runs when the page asks, between frames) and String(format:), which the engine
// only uses for trace text.

import FoundationEssentials

enum DispatchQoS { case utility, userInitiated, background, `default` }

nonisolated(unsafe) var queuedWork: [() -> Void] = []

final class DispatchQueue: @unchecked Sendable {
    init(label: String, qos: DispatchQoS = .default) {}
    func async(execute work: @escaping () -> Void) { queuedWork.append(work) }
}

/// Run up to `limit` queued jobs, oldest first; how many ran.
func drainQueued(limit: Int) -> Int {
    var n = 0
    while !queuedWork.isEmpty && n < limit { queuedWork.removeFirst()(); n += 1 }
    return n
}

extension String {
    /// %d, %f (with width, zero padding and precision) and %@: enough for the engine's trace lines
    init(format: String, _ args: Any...) {
        var out = "", i = format.startIndex, n = 0
        while i < format.endIndex {
            let c = format[i]
            guard c == "%" else { out.append(c); i = format.index(after: i); continue }
            var j = format.index(after: i), spec = ""
            while j < format.endIndex, "0123456789.-+ ".contains(format[j]) { spec.append(format[j]); j = format.index(after: j) }
            guard j < format.endIndex else { break }
            let k = format[j]
            i = format.index(after: j)
            if k == "%" { out += "%"; continue }
            let a: Any? = n < args.count ? args[n] : nil
            n += 1
            let parts = spec.split(separator: ".", omittingEmptySubsequences: false)
            let zero = spec.hasPrefix("0"), width = Int(String((parts.first ?? "").drop(while: { $0 == "0" }))) ?? 0
            var s: String
            if "fge".contains(k) {
                let d = (a as? Double) ?? Double((a as? Float) ?? 0), p = parts.count > 1 ? Int(parts[1]) ?? 6 : 6
                var scale = 1.0
                for _ in 0..<p { scale *= 10 }
                let m = (d * scale).rounded() / scale
                s = p == 0 ? "\(Int(m))" : "\(m)"
            } else {
                s = a.map { "\($0)" } ?? ""
            }
            while s.count < width { s = (zero ? "0" : " ") + s }
            out += s
        }
        self = out
    }
}
