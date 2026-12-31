// Renders the README's banner in 3D: a cassette whose tape runs across to the app, like a bridge.
//
//     swift scripts/assets/make-banner.swift WINDOW.png banner.png
//
// WINDOW.png is a screenshot of the app with a transparent surround.
import AppKit
import SceneKit

let output = CGSize(width: 2560, height: 1000)
let window = NSImage(contentsOfFile: CommandLine.arguments[1])!

func colour(_ hex: Int, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}
func picture(_ width: Double, _ height: Double, _ draw: (CGContext) -> Void) -> NSImage {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw(NSGraphicsContext.current!.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: CGSize(width: width, height: height)); image.addRepresentation(bitmap); return image
}
func write(_ text: String, _ font: NSFont, _ fill: NSColor, at point: CGPoint, kern: Double = 0) {
    NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: fill, .kern: kern]).draw(at: point)
}
func material(_ fill: Any, metal: Double = 0, rough: Double = 0.5) -> SCNMaterial {
    let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = fill; m.metalness.contents = metal; m.roughness.contents = rough; m.isDoubleSided = true; return m
}
func box(_ w: Double, _ h: Double, _ d: Double, round: Double, _ m: SCNMaterial) -> SCNNode {
    let shape = SCNBox(width: w, height: h, length: d, chamferRadius: round); shape.chamferSegmentCount = 12; shape.materials = [m]; return SCNNode(geometry: shape)
}
func slab(_ w: Double, _ h: Double, _ depth: Double, corner: Double, _ m: SCNMaterial) -> SCNNode {
    let path = NSBezierPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), xRadius: corner, yRadius: corner); path.flatness = 0.002
    let shape = SCNShape(path: path, extrusionDepth: depth); shape.chamferRadius = min(depth * 0.4, 0.04); shape.materials = [m]; return SCNNode(geometry: shape)
}
extension SCNNode { @discardableResult func at(_ x: Double, _ y: Double, _ z: Double, in parent: SCNNode) -> SCNNode { position = SCNVector3(x, y, z); parent.addChildNode(self); return self } }

let scene = SCNScene(), root = scene.rootNode
// Soft lamps all around, which show up as highlights on the plastic and the tape.
scene.lightingEnvironment.contents = picture(1024, 512) { c in
    colour(0x20343C).setFill(); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 512))
    for (x, y, w, h, hex) in [(120.0, 330.0, 260.0, 110.0, 0xFFF3DF), (600, 360, 300, 90, 0xD9F6F0), (440, 200, 60, 150, 0xFFFFFF), (900, 190, 60, 170, 0xFFC99A)] {
        c.setShadow(offset: .zero, blur: 40, color: colour(hex).cgColor); colour(hex).setFill(); c.fill(CGRect(x: x, y: y, width: w, height: h))
    }
}
scene.lightingEnvironment.intensity = 2.1

// MARK: The cassette

let cassette = SCNNode(), shell = material(colour(0x15191C), rough: 0.42), darker = material(colour(0x0A0D0F), rough: 0.6)
box(6.2, 3.45, 0.84, round: 0.1, shell).at(0, 0, 0, in: cassette)
for i in 0..<9 { box(0.045, 0.5, 0.03, round: 0.01, darker).at(-2.86 + Double(i) * 0.085, -1.32, 0.42, in: cassette); box(0.045, 0.5, 0.03, round: 0.01, darker).at(2.86 - Double(i) * 0.085, -1.32, 0.42, in: cassette) }
let label = picture(2240, 1080) { c in
    let whole = CGRect(x: 0, y: 0, width: 2240, height: 1080)
    c.addPath(CGPath(roundedRect: whole, cornerWidth: 60, cornerHeight: 60, transform: nil)); c.clip(); colour(0xF6EDDB).setFill(); c.fill(whole)
    for (i, hex) in [0xE4533C, 0xF08A3C, 0xF5B82E, 0x2F9E8F, 0x1F6C93].enumerated() { colour(hex).setFill(); c.fill(CGRect(x: 0, y: Double(i) * 44, width: 2240, height: 44)) }
    write("Beach 1994", NSFont(name: "Bradley Hand Bold", size: 236) ?? .systemFont(ofSize: 230), colour(0x23343C), at: CGPoint(x: 90, y: 762))
    write("T-120", .systemFont(ofSize: 96, weight: .heavy), colour(0xE4533C), at: CGPoint(x: 1860, y: 870))
    colour(0x23343C, 0.25).setFill(); c.fill(CGRect(x: 90, y: 762, width: 2060, height: 5))
}
let sticker = material(label, rough: 0.7); slab(5.5, 2.65, 0.03, corner: 0.14, material(colour(0xF6EDDB), rough: 0.7)).at(0, 0.18, 0.425, in: cassette)
let face = SCNPlane(width: 5.5, height: 2.65); face.cornerRadius = 0.14; face.materials = [sticker]; SCNNode(geometry: face).at(0, 0.18, 0.447, in: cassette)
slab(3.9, 1.12, 0.05, corner: 0.16, material(colour(0x0B1114), rough: 0.25)).at(0, 0.02, 0.45, in: cassette)
for (x, wound) in [(-1.18, 0.53), (1.18, 0.36)] {
    func disc(_ r: Double, _ z: Double, _ m: SCNMaterial) { let s = SCNCylinder(radius: r, height: 0.03); s.radialSegmentCount = 96; s.materials = [m]; let n = SCNNode(geometry: s); n.eulerAngles.x = .pi / 2; n.at(x, 0.02, z, in: cassette) }
    disc(wound, 0.48, material(colour(0x3A2720), metal: 0.3, rough: 0.35)); disc(0.27, 0.5, material(colour(0xEFEBE2), rough: 0.5)); disc(0.17, 0.515, darker)
    for i in 0..<6 { let tooth = box(0.05, 0.1, 0.04, round: 0.01, material(colour(0xEFEBE2))), a = Double(i) * .pi / 3 + 0.3; tooth.eulerAngles.z = CGFloat(a - .pi / 2); tooth.at(x + cos(a) * 0.14, 0.02 + sin(a) * 0.14, 0.53, in: cassette) }
}
cassette.eulerAngles = SCNVector3(-0.1, 0.42, 0.1)
cassette.scale = SCNVector3(0.86, 0.86, 0.86)
cassette.at(-0.75, -0.78, 1.0, in: root)

// MARK: The app

let app = SCNNode(), screen = SCNMaterial(); screen.lightingModel = .constant; screen.diffuse.contents = window; screen.diffuse.mipFilter = .linear; screen.diffuse.maxAnisotropy = 16
let wide = 6.7, tall = wide * window.size.height / window.size.width
slab(wide - 0.02, tall - 0.02, 0.12, corner: 0.09, material(colour(0xC9D2D2), metal: 0.6, rough: 0.3)).at(0, 0, -0.07, in: app)
let pane = SCNPlane(width: wide, height: tall); pane.materials = [screen]; SCNNode(geometry: pane).at(0, 0, 0.001, in: app)
app.eulerAngles = SCNVector3(-0.02, -0.34, 0.0)
app.at(5.45, 0.0, -0.6, in: root)

// MARK: The tape, from the cassette up and over to the app

func ribbon(from a: SCNVector3, _ b: SCNVector3, _ c: SCNVector3, to d: SCNVector3, width: Double, _ m: SCNMaterial) -> SCNNode {
    var points: [SCNVector3] = [], normals: [SCNVector3] = [], places: [CGPoint] = [], corners: [Int32] = []
    let steps = 240
    func along(_ t: Double) -> SIMD3<Double> {
        let p = [a, b, c, d].map { SIMD3(Double($0.x), Double($0.y), Double($0.z)) }, u = 1 - t
        return p[0] * (u * u * u) + p[1] * (3 * u * u * t) + p[2] * (3 * u * t * t) + p[3] * (t * t * t)
    }
    for i in 0...steps {
        let t = Double(i) / Double(steps), here = along(t), ahead = simd_normalize(along(t + 0.001) - along(t - 0.001))
        let lean = 0.35 + 0.5 * sin(t * .pi), across = SIMD3(1 - t, sin(lean), cos(lean) * min(1, t * 2) - 0.4 * (1 - t)), side = simd_normalize(across - ahead * simd_dot(across, ahead)), up = simd_normalize(simd_cross(side, ahead))
        for s in [-0.5, 0.5] {
            let p = here + side * width * s
            points.append(SCNVector3(p.x, p.y, p.z)); normals.append(SCNVector3(up.x, up.y, up.z)); places.append(CGPoint(x: t, y: s + 0.5))
        }
        if i < steps { let k = Int32(i * 2); corners += [k, k + 1, k + 2, k + 1, k + 3, k + 2] }
    }
    let shape = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: places)], elements: [SCNGeometryElement(indices: corners, primitiveType: .triangles)])
    shape.materials = [m]; return SCNNode(geometry: shape)
}
let film = material(picture(2048, 64) { c in
    NSGradient(colors: [colour(0x3A2A24), colour(0x4B3229), colour(0x2F7F78), colour(0x6FE0C4)], atLocations: [0, 0.3, 0.6, 1], colorSpace: .sRGB)!.draw(in: CGRect(x: 0, y: 0, width: 2048, height: 64), angle: 0)
}, metal: 0.55, rough: 0.24)
film.emission.contents = picture(2048, 64) { c in
    NSGradient(colors: [.black, .black, colour(0x1C6A60), colour(0x4FC9AE)], atLocations: [0, 0.35, 0.75, 1], colorSpace: .sRGB)!.draw(in: CGRect(x: 0, y: 0, width: 2048, height: 64), angle: 0)
}
root.addChildNode(ribbon(from: SCNVector3(0.1, 0.1, 0.62), SCNVector3(0.2, 4.6, 0.5), SCNVector3(3.7, 4.3, -1.2), to: SCNVector3(4.6, 1.2, -1.5), width: 0.7, film))

// MARK: Light and camera

let ground = SCNFloor(); ground.reflectivity = 0.12; ground.reflectionFalloffEnd = 3; ground.materials = [material(colour(0x12323B), rough: 0.55)]; SCNNode(geometry: ground).at(0, -3.05, 0, in: root)
scene.background.contents = colour(0x0E2A33)
scene.fogColor = colour(0x0E2A33); scene.fogStartDistance = 17; scene.fogEndDistance = 34
let sun = SCNNode(); sun.light = SCNLight(); sun.light!.type = .directional; sun.light!.intensity = 1700; sun.light!.color = colour(0xFFEBD0); sun.light!.castsShadow = true
sun.light!.shadowRadius = 14; sun.light!.shadowSampleCount = 64; sun.light!.shadowMapSize = CGSize(width: 4096, height: 4096); sun.light!.shadowColor = colour(0x000000, 0.55); sun.light!.orthographicScale = 14
sun.eulerAngles = SCNVector3(-0.95, -0.55, 0); sun.at(-4, 9, 8, in: root)
let eye = SCNNode(); eye.camera = SCNCamera(); eye.camera!.fieldOfView = 27; eye.camera!.wantsHDR = true; eye.camera!.wantsExposureAdaptation = false
eye.camera!.screenSpaceAmbientOcclusionIntensity = 1.1; eye.camera!.screenSpaceAmbientOcclusionRadius = 0.5
eye.at(0, 0.55, 15.2, in: root)

let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil); renderer.scene = scene; renderer.pointOfView = eye
let render = renderer.snapshot(atTime: 0, with: CGSize(width: output.width * 2, height: output.height * 2), antialiasingMode: .multisampling4X)

// MARK: Put together, with the words drawn flat so they stay crisp

let banner = picture(output.width, output.height) { c in
    c.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: output), cornerWidth: 56, cornerHeight: 56, transform: nil)); c.clip(); c.interpolationQuality = .high
    render.draw(in: CGRect(origin: .zero, size: output))
    NSGradient(colors: [colour(0x0B222A, 0.85), colour(0x0B222A, 0)])!.draw(in: CGRect(x: 0, y: 0, width: 1050, height: output.height), angle: 0)
    write("TapeBridge", .systemFont(ofSize: 148, weight: .bold), .white, at: CGPoint(x: 112, y: 560), kern: -4)
    let plain = NSFont.systemFont(ofSize: 54, weight: .medium)
    write("Your old tapes,", plain, colour(0xCFE9E3), at: CGPoint(x: 120, y: 462)); write("safe on your Mac.", plain, colour(0xCFE9E3), at: CGPoint(x: 120, y: 392))
}
try (banner.representations[0] as! NSBitmapImageRep).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
