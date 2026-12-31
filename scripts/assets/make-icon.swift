import AppKit
// Original vector artwork, rendered to the macOS icon set at build-design time.
let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath:out,withIntermediateDirectories:true)
func makeIcon(_ size:Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    let transform = NSAffineTransform(); transform.scale(by:CGFloat(size)/1024); transform.concat()
    let plate = NSBezierPath(roundedRect:NSRect(x:82,y:82,width:860,height:860),xRadius:190,yRadius:190)
    NSGradient(starting:NSColor(srgbRed:0.10,green:0.26,blue:0.32,alpha:1),ending:NSColor(srgbRed:0.035,green:0.075,blue:0.12,alpha:1))!.draw(in:plate,angle:110)
    NSColor(srgbRed:0.45,green:0.87,blue:0.84,alpha:0.28).setStroke(); plate.lineWidth=5; plate.stroke()
    let tape = NSBezierPath(roundedRect:NSRect(x:206,y:324,width:612,height:391),xRadius:70,yRadius:70)
    NSColor(srgbRed:0.13,green:0.42,blue:0.45,alpha:1).setFill(); tape.fill()
    let label = NSBezierPath(roundedRect:NSRect(x:257,y:443,width:510,height:222),xRadius:38,yRadius:38)
    NSColor(srgbRed:0.68,green:0.95,blue:0.86,alpha:1).setFill();label.fill()
    let dark=NSColor(srgbRed:0.045,green:0.17,blue:0.20,alpha:1)
    dark.setStroke();let belt = NSBezierPath();belt.move(to:NSPoint(x:360,y:553));belt.line(to:NSPoint(x:664,y:553));belt.lineWidth=28;belt.stroke()
    for x in [360,664] {
        dark.setFill();NSBezierPath(ovalIn:NSRect(x:x-82,y:471,width:164,height:164)).fill()
        NSColor(srgbRed:0.68,green:0.95,blue:0.86,alpha:1).setFill();NSBezierPath(ovalIn:NSRect(x:x-38,y:515,width:76,height:76)).fill()
        dark.setFill();NSBezierPath(ovalIn:NSRect(x:x-12,y:541,width:24,height:24)).fill()
    }
    // A simple USB connector emerging from the cassette, suggesting a bridge to digital.
    let cord = NSBezierPath();cord.move(to:NSPoint(x:512,y:324));cord.line(to:NSPoint(x:512,y:253));cord.curve(to:NSPoint(x:648,y:228),controlPoint1:NSPoint(x:512,y:204),controlPoint2:NSPoint(x:601,y:228));cord.lineWidth=29;cord.lineCapStyle = .round
    NSColor(srgbRed:0.62,green:0.93,blue:0.82,alpha:1).setStroke();cord.stroke()
    let plug = NSBezierPath(roundedRect:NSRect(x:646,y:194,width:96,height:68),xRadius:16,yRadius:16)
    NSColor(srgbRed:0.62,green:0.93,blue:0.82,alpha:1).setFill();plug.fill()
    NSColor(srgbRed:0.89,green:0.98,blue:0.96,alpha:1).setFill();NSBezierPath(roundedRect:NSRect(x:730,y:207,width:63,height:42),xRadius:6,yRadius:6).fill()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using:.png,properties:[:])!
}
for size in [16,32,128,256,512] {
    try makeIcon(size).write(to:URL(fileURLWithPath:"\(out)/icon_\(size)x\(size).png"))
    try makeIcon(size*2).write(to:URL(fileURLWithPath:"\(out)/icon_\(size)x\(size)@2x.png"))
}
