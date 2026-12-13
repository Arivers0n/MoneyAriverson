import Foundation
import CoreGraphics
import ImageIO

func sample(_ file: String) -> [String: Int]? {
    let sourceURL = URL(fileURLWithPath: file)
    guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          CGImageSourceGetCount(src) == 1,
          let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
          image.width >= 640, image.height >= 900, image.width * image.height <= 16_000_000
    else { return nil }
    let side = 96
    var buffer = [UInt8](repeating: 0, count: side * side * 4)
    let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
        let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format)
        else { return false }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
        return true
    }
    guard ok else { return nil }
    var samples = [Int]()
    // Ignore status and home indicators: an empty view plus system chrome is not a valid preview.
    for y in 8..<(side - 8) {
        for x in 3..<(side - 3) {
            let index = 4 * (y * side + x)
            let luma = (54 * Int(buffer[index]) + 183 * Int(buffer[index+1]) + 19 * Int(buffer[index+2])) / 256
            samples.append(luma)
        }
    }
    let mean = samples.reduce(0, +) / samples.count
    let variance = samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / samples.count
    guard variance >= 45, Set(samples).count >= 25 else { return nil }
    return ["width": image.width, "height": image.height, "mean": mean, "variance": variance]
}

guard CommandLine.arguments.count == 2, let stats = sample(CommandLine.arguments[1]) else {
    exit(2)
}
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: stats, options: [.sortedKeys]))
