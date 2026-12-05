// Baut aus den Einzelbildern von DemoRecorder ein animiertes GIF.
//   swiftc -O Tools/make-gif.swift -o .build/make-gif
//   .build/make-gif <Bildordner> <Ausgabe.gif> [Haltezeit am Ende in s]
//
// Eigener Encoder statt ImageIO: ImageIO schreibt jedes Bild vollständig. Hier enthält
// jedes Bild nur das Rechteck, das sich geändert hat, und unveränderte Pixel darin sind
// transparent. Das macht das GIF um ein Vielfaches kleiner.
import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data("Aufruf: make-gif <Bildordner> <Ausgabe.gif> [Haltezeit]\n".utf8))
    exit(1)
}
let dir = URL(fileURLWithPath: args[1])
let output = URL(fileURLWithPath: args[2])
let hold = args.count > 3 ? Double(args[3]) ?? 3 : 3

let times = (try? String(contentsOf: dir.appendingPathComponent("times.txt"), encoding: .utf8))?
    .split(separator: "\n").compactMap { Double($0) } ?? []
let files = (try FileManager.default.contentsOfDirectory(atPath: dir.path))
    .filter { $0.hasPrefix("frame-") && $0.hasSuffix(".png") }.sorted()
guard !files.isEmpty, times.count == files.count else {
    FileHandle.standardError.write(Data("Bilder und times.txt passen nicht zusammen\n".utf8))
    exit(1)
}

// MARK: Bilder laden (RGBA, deckend)

func loadPixels(_ url: URL) -> (width: Int, height: Int, pixels: [UInt32]) {
    let image = NSImage(contentsOf: url)!
    var rect = NSRect(origin: .zero, size: image.size)
    let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
    let width = cg.width, height = cg.height
    var pixels = [UInt32](repeating: 0, count: width * height)
    pixels.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.setFillColor(.white)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    // Feiner Rahmen, damit sich das helle Fenster von einer hellen Seite abhebt.
    let border: UInt32 = 0x00C8_C8C8
    for x in 0..<width { pixels[x] = border; pixels[(height - 1) * width + x] = border }
    for y in 0..<height { pixels[y * width] = border; pixels[y * width + width - 1] = border }
    return (width, height, pixels.map { $0 & 0x00FF_FFFF })
}

let first = loadPixels(dir.appendingPathComponent(files[0]))
let width = first.width, height = first.height
print("\(files.count) Bilder, \(width)×\(height)")

// MARK: Palette (Median Cut über Stichproben, 255 Farben + Transparenz)

var histogram: [UInt32: Int] = [:]
for (i, file) in files.enumerated() where i % 8 == 0 || i == files.count - 1 {
    for p in loadPixels(dir.appendingPathComponent(file)).pixels { histogram[p, default: 0] += 1 }
}

struct Entry { var color: UInt32; var count: Int }
func channel(_ c: UInt32, _ k: Int) -> Int { Int((c >> (UInt32(k) * 8)) & 0xFF) }

var boxes: [[Entry]] = [histogram.map { Entry(color: $0.key, count: $0.value) }]
while boxes.count < 255 {
    // Die Box mit der größten gewichteten Spannweite teilen.
    var best = -1, bestScore = 0, bestChannel = 0
    for (i, box) in boxes.enumerated() where box.count > 1 {
        for k in 0..<3 {
            let values = box.map { channel($0.color, k) }
            let range = values.max()! - values.min()!
            let weight = box.reduce(0) { $0 + $1.count }
            let score = range * Int(Double(weight).squareRoot())
            if score > bestScore { bestScore = score; best = i; bestChannel = k }
        }
    }
    guard best >= 0 else { break }
    let sorted = boxes[best].sorted { channel($0.color, bestChannel) < channel($1.color, bestChannel) }
    let total = sorted.reduce(0) { $0 + $1.count }
    var acc = 0, cut = 1
    for (i, e) in sorted.enumerated() {
        acc += e.count
        if acc * 2 >= total { cut = max(1, min(sorted.count - 1, i + 1)); break }
    }
    boxes[best] = Array(sorted[..<cut])
    boxes.append(Array(sorted[cut...]))
}
var palette: [(Int, Int, Int)] = boxes.map { box in
    let total = box.reduce(0) { $0 + $1.count }
    func avg(_ k: Int) -> Int { box.reduce(0) { $0 + channel($1.color, k) * $1.count } / max(total, 1) }
    return (avg(0), avg(1), avg(2))
}
while palette.count < 255 { palette.append((0, 0, 0)) }
let transparent: UInt8 = 255
print("Palette: \(boxes.count) Farben aus \(histogram.count)")

var nearestCache: [UInt32: UInt8] = [:]
func index(of c: UInt32) -> UInt8 {
    if let hit = nearestCache[c] { return hit }
    let r = channel(c, 0), g = channel(c, 1), b = channel(c, 2)
    var best = 0, bestDistance = Int.max
    for (i, p) in palette.enumerated() {
        let d = (r - p.0) * (r - p.0) * 3 + (g - p.1) * (g - p.1) * 4 + (b - p.2) * (b - p.2) * 2
        if d < bestDistance { bestDistance = d; best = i }
    }
    nearestCache[c] = UInt8(best)
    return UInt8(best)
}

// MARK: LZW

func lzw(_ indices: [UInt8]) -> [UInt8] {
    let minCodeSize = 8, clear = 256, end = 257
    var out: [UInt8] = [], bitBuffer = 0, bitCount = 0
    var codeSize = minCodeSize + 1, next = end + 1
    var table: [Int: Int] = [:]
    func emit(_ code: Int) {
        bitBuffer |= code << bitCount
        bitCount += codeSize
        while bitCount >= 8 { out.append(UInt8(bitBuffer & 0xFF)); bitBuffer >>= 8; bitCount -= 8 }
    }
    emit(clear)
    var prefix = Int(indices[0])
    for p in indices.dropFirst() {
        let key = prefix << 8 | Int(p)
        if let code = table[key] { prefix = code; continue }
        emit(prefix)
        if next < 4096 {
            table[key] = next
            if next == 1 << codeSize { codeSize += 1 }
            next += 1
        } else {
            emit(clear)
            table.removeAll(keepingCapacity: true)
            codeSize = minCodeSize + 1
            next = end + 1
        }
        prefix = Int(p)
    }
    emit(prefix)
    emit(end)
    if bitCount > 0 { out.append(UInt8(bitBuffer & 0xFF)) }
    return out
}

// MARK: GIF schreiben

var gif = Data("GIF89a".utf8)
func u16(_ v: Int) { gif.append(UInt8(v & 0xFF)); gif.append(UInt8(v >> 8 & 0xFF)) }
u16(width); u16(height)
gif.append(contentsOf: [0xF7, 0, 0])
for p in palette { gif.append(contentsOf: [UInt8(p.0), UInt8(p.1), UInt8(p.2)]) }
gif.append(contentsOf: [0, 0, 0]) // Index 255: transparent
gif.append(contentsOf: [0x21, 0xFF, 0x0B] + Array("NETSCAPE2.0".utf8) + [0x03, 0x01, 0x00, 0x00, 0x00])

struct Frame { var x: Int, y: Int, w: Int, h: Int, data: [UInt8]; var delay: Double }
var frames: [Frame] = []
var shown = [UInt8](repeating: transparent, count: width * height)

for (n, file) in files.enumerated() {
    let pixels = n == 0 ? first.pixels : loadPixels(dir.appendingPathComponent(file)).pixels
    let indices = pixels.map(index(of:))
    var minX = width, minY = height, maxX = -1, maxY = -1
    for y in 0..<height {
        let row = y * width
        for x in 0..<width where indices[row + x] != shown[row + x] {
            if x < minX { minX = x }; if x > maxX { maxX = x }
            if y < minY { minY = y }; if y > maxY { maxY = y }
        }
    }
    let delay = (n + 1 < times.count ? times[n + 1] : times[n] + hold) - times[n]
    if maxX < 0 {
        // Unverändert: Standzeit dem vorigen Bild zuschlagen.
        frames[frames.count - 1].delay += delay
        continue
    }
    var data: [UInt8] = []
    data.reserveCapacity((maxX - minX + 1) * (maxY - minY + 1))
    for y in minY...maxY {
        for x in minX...maxX {
            let i = y * width + x
            data.append(n > 0 && indices[i] == shown[i] ? transparent : indices[i])
            shown[i] = indices[i]
        }
    }
    frames.append(Frame(x: minX, y: minY, w: maxX - minX + 1, h: maxY - minY + 1, data: data, delay: delay))
}

for frame in frames {
    gif.append(contentsOf: [0x21, 0xF9, 0x04, 0x05])
    u16(max(2, Int((frame.delay * 100).rounded())))
    gif.append(contentsOf: [transparent, 0x00])
    gif.append(0x2C)
    u16(frame.x); u16(frame.y); u16(frame.w); u16(frame.h)
    gif.append(0x00)
    gif.append(8)
    let compressed = lzw(frame.data)
    var offset = 0
    while offset < compressed.count {
        let n = min(255, compressed.count - offset)
        gif.append(UInt8(n))
        gif.append(contentsOf: compressed[offset..<offset + n])
        offset += n
    }
    gif.append(0x00)
}
gif.append(0x3B)
try gif.write(to: output)
print("\(frames.count) Bilder im GIF, \(gif.count / 1024) KB → \(output.path)")
