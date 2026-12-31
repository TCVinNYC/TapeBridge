// Draws the made-up holiday video in the README's pictures, then wears it down like a tape. Nobody's real tapes are used.
//
//     swiftc -O scripts/assets/make-demo-tape.swift -o /tmp/make-demo-tape && /tmp/make-demo-tape "Beach 1994.mp4"
//
// Needs ffmpeg. With a second file name, it also saves the clean first picture there.
import AppKit

let size = CGSize(width: 1440, height: 1080), seconds = 12.0, rate = 60000.0 / 1001
let sand = 300.0, horizon = 600.0 // from the bottom

func colour(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}
func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
}
/// Always the same "random" numbers, so every picture agrees on where things are.
func scatter(_ i: Int, _ salt: Int) -> Double { let x = sin(Double(i) * 127.1 + Double(salt) * 311.7) * 43758.5453; return x - floor(x) }

func sky(_ c: CGContext) {
    c.drawLinearGradient(gradient([(0, colour(0xFFD9A0)), (0.35, colour(0xF7B58A)), (0.7, colour(0x7FB2C9)), (1, colour(0x3E7FB0))]),
                         start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: size.height), options: [])
    let sun = CGPoint(x: 1010, y: horizon + 150)
    c.drawRadialGradient(gradient([(0, colour(0xFFF4CC, 0.95)), (0.18, colour(0xFFE2A0, 0.55)), (1, colour(0xFFD9A0, 0))]), startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 420, options: [])
    c.setFillColor(colour(0xFFF6D8)); c.fillEllipse(in: CGRect(x: sun.x - 62, y: sun.y - 62, width: 124, height: 124))
}

func clouds(_ c: CGContext, _ t: Double) {
    for (i, cloud) in [(180.0, 930.0, 1.2), (560, 850, 0.8), (1200, 960, 1.0), (820, 1010, 0.6)].enumerated() {
        c.saveGState(); c.setAlpha(0.82); c.beginTransparencyLayer(auxiliaryInfo: nil); c.setFillColor(colour(0xFFF1E2))
        for puff in 0..<9 {
            let along = Double(puff) / 8 - 0.5, w = (150 - abs(along) * 150) * cloud.2 + 40
            c.fillEllipse(in: CGRect(x: cloud.0 + along * 330 * cloud.2 + t * 4, y: cloud.1 + scatter(puff, i) * 16, width: w, height: w * 0.42))
        }
        c.endTransparencyLayer(); c.restoreGState()
    }
}

func island(_ c: CGContext) {
    let p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: horizon))
    for x in stride(from: 0.0, through: 520, by: 10) { p.addLine(to: CGPoint(x: x, y: horizon + max(0, 66 * sin((x + 60) / 185) + 22 * sin(x / 41) + 10) * (1 - x / 540))) }
    p.closeSubpath(); c.addPath(p); c.setFillColor(colour(0x5F7F94)); c.fillPath()
}

func sea(_ c: CGContext, _ t: Double) {
    c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: size.width, height: horizon))
    c.drawLinearGradient(gradient([(0, colour(0x59C3BE)), (0.45, colour(0x2B8FA6)), (1, colour(0x1F6C93))]), start: CGPoint(x: 0, y: sand - 30), end: CGPoint(x: 0, y: horizon), options: [])
    for i in 0..<420 { // glitter, thickest under the sun
        let depth = pow(scatter(i, 1), 1.4), y = horizon - 6 - depth * 290, underSun = i % 3 != 0
        let x = underSun ? 1010 + (scatter(i, 2) - 0.5) * (120 + depth * 420) : scatter(i, 3) * size.width
        let shine = max(0, sin(t * (1.6 + scatter(i, 4) * 2) + scatter(i, 5) * 6.3)), w = 14 + depth * 62
        c.setFillColor(underSun ? colour(0xFFEDBE, shine * 0.75) : colour(0xD5F3EE, shine * 0.4))
        c.fillEllipse(in: CGRect(x: x - w / 2 + sin(t + Double(i)) * 5, y: y, width: w, height: 2.5 + depth * 4))
    }
    c.restoreGState()
}

func boat(_ c: CGContext, _ t: Double) {
    c.saveGState(); c.translateBy(x: 520 + t * 9, y: horizon - 52 + sin(t * 1.7) * 3); c.rotate(by: sin(t * 1.3) * 0.02)
    func shape(_ points: [(Double, Double)], _ fill: CGColor) { c.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }); c.closePath(); c.setFillColor(fill); c.fillPath() }
    shape([(-70, 18), (78, 18), (52, -12), (-50, -12)], colour(0x8C3B2E)); shape([(-70, 18), (78, 18), (74, 11), (-66, 11)], colour(0xF3E6D0))
    shape([(4, 26), (4, 190), (84, 34)], colour(0xFFF8EA)); shape([(-4, 26), (-4, 172), (-62, 34)], colour(0xF26D4F))
    c.setFillColor(colour(0x5B3A29)); c.fill(CGRect(x: -3, y: 16, width: 6, height: 182))
    c.restoreGState()
}

func beach(_ c: CGContext, _ t: Double) {
    func shore(_ x: Double, _ reach: Double) -> Double { sand + 14 * sin(x / 210 + 0.6) + 7 * sin(x / 73 + t * 0.6) - reach }
    func edge(_ reach: Double) -> CGPath {
        let p = CGMutablePath(); p.move(to: .zero)
        for x in stride(from: 0.0, through: size.width, by: 8) { p.addLine(to: CGPoint(x: x, y: shore(x, reach))) }
        p.addLine(to: CGPoint(x: size.width, y: 0)); p.closeSubpath(); return p
    }
    let wave = 22 * sin(t * 0.9)
    c.addPath(edge(-14 + wave)); c.setFillColor(colour(0xFFFFFF, 0.85)); c.fillPath()
    c.addPath(edge(4 + wave)); c.setFillColor(colour(0xC79D6E)); c.fillPath()
    c.saveGState(); c.addPath(edge(38 + wave * 0.4)); c.clip()
    c.drawLinearGradient(gradient([(0, colour(0xE9C48F)), (1, colour(0xF3D9AC))]), start: .zero, end: CGPoint(x: 0, y: sand), options: [])
    for i in 0..<900 { c.setFillColor(i % 2 == 0 ? colour(0xB98A58, 0.35) : colour(0xFFF3D6, 0.5)); c.fillEllipse(in: CGRect(x: scatter(i, 7) * size.width, y: scatter(i, 8) * sand, width: 5, height: 3)) }
    c.restoreGState()
}

func shadow(_ c: CGContext, _ x: Double, _ y: Double, _ w: Double, _ strength: Double = 0.3) {
    c.setFillColor(colour(0x6E4A2C, strength)); c.fillEllipse(in: CGRect(x: x - w / 2, y: y - w * 0.09, width: w, height: w * 0.18))
}

func parasol(_ c: CGContext, _ t: Double) {
    shadow(c, 330, 92, 440)
    c.addLines(between: [(120, 60), (420, 60), (470, 104), (176, 104)].map { CGPoint(x: $0.0, y: $0.1) }); c.closePath(); c.setFillColor(colour(0x2F7F86)); c.fillPath()
    for i in 0..<4 { let x = 150 + Double(i) * 74; c.addLines(between: [(x, 60), (x + 26, 60), (x + 78, 104), (x + 52, 104)].map { CGPoint(x: $0.0, y: $0.1) }); c.closePath(); c.setFillColor(colour(0xF7E8CB)); c.fillPath() }
    c.saveGState(); c.translateBy(x: 262, y: 84); c.rotate(by: 0.14 + sin(t * 1.1) * 0.008)
    c.setFillColor(colour(0xF5EBDD)); c.fill(CGRect(x: -6, y: 0, width: 12, height: 430))
    let colours = [0xE4533C, 0xFFF2DC, 0xE4533C, 0xFFF2DC, 0xE4533C, 0xFFF2DC, 0xE4533C]
    for i in 0..<7 { // a dome cut into slices
        let a = -230 + 460 * Double(i) / 7, b = -230 + 460 * Double(i + 1) / 7, p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 500)); p.addQuadCurve(to: CGPoint(x: a, y: 350), control: CGPoint(x: a * 0.94, y: 478))
        p.addQuadCurve(to: CGPoint(x: b, y: 350), control: CGPoint(x: (a + b) / 2, y: 372)); p.addQuadCurve(to: CGPoint(x: 0, y: 500), control: CGPoint(x: b * 0.94, y: 478))
        c.addPath(p); c.setFillColor(colour(colours[i])); c.fillPath()
    }
    c.setFillColor(colour(0xF5EBDD)); c.fillEllipse(in: CGRect(x: -9, y: 494, width: 18, height: 22))
    c.restoreGState()
}

func castle(_ c: CGContext, _ t: Double) {
    shadow(c, 1180, 66, 330)
    func block(_ x: Double, _ w: Double, _ h: Double) {
        c.setFillColor(colour(0xD9A766)); c.fill(CGRect(x: x, y: 64, width: w, height: h)); c.setFillColor(colour(0xBE8A4E)); c.fill(CGRect(x: x, y: 64, width: w * 0.3, height: h))
        for i in 0..<3 { c.setFillColor(i == 0 ? colour(0xBE8A4E) : colour(0xD9A766)); c.fill(CGRect(x: x + Double(i) * w * 0.38, y: 64 + h, width: w * 0.24, height: 16)) }
    }
    block(1120, 130, 96); block(1064, 66, 128); block(1240, 66, 128); block(1152, 66, 168)
    c.setFillColor(colour(0x7A5230)); c.addPath(CGPath(roundedRect: CGRect(x: 1168, y: 64, width: 34, height: 52), cornerWidth: 17, cornerHeight: 17, transform: nil)); c.fillPath()
    c.setFillColor(colour(0x5B3A29)); c.fill(CGRect(x: 1183, y: 246, width: 5, height: 74))
    let p = CGMutablePath(); p.move(to: CGPoint(x: 1188, y: 318))
    for x in stride(from: 0.0, through: 64, by: 4) { p.addLine(to: CGPoint(x: 1188 + x, y: 318 - x * 0.12 + sin(t * 9 - x / 9) * 4 * x / 64)) }
    for x in stride(from: 64.0, through: 0, by: -4) { p.addLine(to: CGPoint(x: 1188 + x, y: 278 + x * 0.12 + sin(t * 9 - x / 9) * 4 * x / 64)) }
    p.closeSubpath(); c.addPath(p); c.setFillColor(colour(0x2F9E8F)); c.fillPath()
}

func ball(_ c: CGContext, _ t: Double) {
    let along = (t + 4.4).truncatingRemainder(dividingBy: seconds) / seconds, x = -120 + along * (size.width + 240), r = 74.0
    let bounce = abs(sin((t + 4.4) * 2.3)), y = 74 + r + bounce * 215
    shadow(c, x, 66, 190 - bounce * 70, 0.36 - bounce * 0.2)
    c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: -t * 2.2)
    c.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)); c.clip()
    for (i, hex) in [0xFFFDF5, 0xE4533C, 0xFFFDF5, 0xF5B82E, 0xFFFDF5, 0x2F7FC1].enumerated() {
        let a = Double(i) * .pi / 3, p = CGMutablePath(); p.move(to: CGPoint(x: 14, y: 20))
        p.addArc(center: .zero, radius: r * 1.5, startAngle: a, endAngle: a + .pi / 3, clockwise: false); p.closeSubpath()
        c.addPath(p); c.setFillColor(colour(hex)); c.fillPath()
    }
    c.setFillColor(colour(0xFFFDF5)); c.fillEllipse(in: CGRect(x: 3, y: 9, width: 22, height: 22)); c.restoreGState()
    c.saveGState(); c.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)); c.clip()
    let light = CGPoint(x: x + 26, y: y + 30)
    c.drawRadialGradient(gradient([(0, colour(0xFFFFFF, 0.35)), (0.5, colour(0xFFFFFF, 0)), (1, colour(0x4A2B1A, 0.45))]), startCenter: light, startRadius: 0, endCenter: light, endRadius: r * 1.75, options: [])
    c.restoreGState()
}

func palm(_ c: CGContext, _ t: Double) {
    for i in 0..<5 {
        c.saveGState(); c.translateBy(x: size.width + 30, y: size.height + 20); c.rotate(by: .pi + 0.16 + Double(i) * 0.24 + sin(t * 1.2 + Double(i)) * 0.018)
        let length = 560 - Double(i) * 34
        c.setStrokeColor(colour(0x1F4A3A)); c.setLineWidth(7); c.move(to: .zero); c.addQuadCurve(to: CGPoint(x: length, y: 70), control: CGPoint(x: length * 0.5, y: -40)); c.strokePath()
        for leaf in 4..<30 {
            let u = Double(leaf) / 30, base = CGPoint(x: length * u, y: 2 * (1 - u) * u * -40 + u * u * 70), long = 118 * sin(u * 2.7 + 0.35)
            for side in [-1.0, 1.0] {
                let tip = CGPoint(x: base.x + long * 0.62, y: base.y + side * long * 0.75), p = CGMutablePath(); p.move(to: base)
                p.addQuadCurve(to: tip, control: CGPoint(x: base.x + long * 0.42, y: base.y + side * long * 0.22)); p.addQuadCurve(to: CGPoint(x: base.x + 13, y: base.y), control: CGPoint(x: base.x + long * 0.5, y: base.y + side * long * 0.3))
                c.addPath(p); c.setFillColor(side > 0 ? colour(0x24604A) : colour(0x2F7657)); c.fillPath()
            }
        }
        c.restoreGState()
    }
}

func draw(_ c: CGContext, at t: Double) {
    c.saveGState() // held by hand
    c.translateBy(x: size.width / 2, y: size.height / 2); c.scaleBy(x: 1.035, y: 1.035); c.rotate(by: sin(t * 0.7) * 0.004)
    c.translateBy(x: -size.width / 2 + sin(t * 0.9) * 9 + sin(t * 2.3) * 3, y: -size.height / 2 + sin(t * 1.3 + 1) * 7)
    sky(c); clouds(c, t); island(c); sea(c, t); boat(c, t); beach(c, t); parasol(c, t); castle(c, t); ball(c, t); palm(c, t)
    c.restoreGState()
}

let arguments = CommandLine.arguments
let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
if arguments.count > 2 {
    draw(context, at: 0)
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[2]))
}

// A tape keeps little detail and even less colour, adds grain to both, leaves thin blank edges, and fades.
let worn = "scale=720:480:flags=area,format=yuv444p,gblur=sigma=0.7:sigmaV=0.25:planes=1,gblur=sigma=5:sigmaV=0.8:planes=6"
    + ",eq=contrast=0.80:brightness=0.035:saturation=0.66:gamma=1.04,noise=c0s=15:c0f=t:c1s=9:c1f=t:c2s=9:c2f=t,gblur=sigma=0.5:sigmaV=0:planes=1,gblur=sigma=2.2:sigmaV=0.7:planes=6"
    + ",drawbox=x=0:y=0:w=8:h=480:color=black:t=fill,drawbox=x=710:y=0:w=10:h=480:color=black:t=fill,format=yuv420p,setsar=8/9"
let ffmpeg = Process(), pipe = Pipe()
ffmpeg.executableURL = URL(fileURLWithPath: "/usr/bin/env")
ffmpeg.arguments = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(Int(size.width))x\(Int(size.height))", "-r", "60000/1001", "-i", "-",
                    "-f", "lavfi", "-i", "anoisesrc=d=\(seconds):c=pink:a=0.05,tremolo=f=0.18:d=0.8,lowpass=f=1800,aformat=channel_layouts=stereo", // the sea
                    "-vf", worn, "-c:v", "libx264", "-crf", "12", "-preset", "medium", "-c:a", "aac", "-b:a", "192k", "-shortest", arguments[1]]
ffmpeg.standardInput = pipe
try ffmpeg.run()
for i in 0..<Int(seconds * rate) {
    draw(context, at: Double(i) / rate)
    pipe.fileHandleForWriting.write(Data(bytes: context.data!, count: Int(size.width * size.height) * 4))
}
try pipe.fileHandleForWriting.close()
ffmpeg.waitUntilExit()
exit(ffmpeg.terminationStatus)
