import AppKit
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let n = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let tile = NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844),xRadius:192,yRadius:192)
        NSGradient(starting:NSColor(red:0.04,green:0.16,blue:0.32,alpha:1),ending:NSColor(red:0.02,green:0.69,blue:0.68,alpha:1))!.draw(in:tile,angle:60)
        NSColor.white.withAlphaComponent(0.30).setStroke()
        let edge = NSBezierPath(roundedRect:NSRect(x:110,y:110,width:804,height:804),xRadius:175,yRadius:175)
        edge.lineWidth = 10
        edge.stroke()
        let brass = NSColor(red:1,green:0.84,blue:0.53,alpha:1)
        brass.setStroke()
        for i in 0..<12 {
            let a = CGFloat(i) * .pi / 6
            let tick = NSBezierPath()
            tick.move(to:NSPoint(x:512+318*cos(a),y:512+318*sin(a)))
            tick.line(to:NSPoint(x:512+354*cos(a),y:512+354*sin(a)))
            tick.lineWidth = i % 3 == 0 ? 20 : 10
            tick.lineCapStyle = .round
            tick.stroke()
        }
        NSColor.white.set()
        let ring = NSBezierPath(ovalIn:NSRect(x:243,y:243,width:538,height:538))
        ring.lineWidth = 48
        ring.stroke()
        brass.setFill()
        NSBezierPath(ovalIn:NSRect(x:415,y:476,width:194,height:194)).fill()
        NSBezierPath(roundedRect:NSRect(x:470,y:355,width:84,height:165),xRadius:30,yRadius:30).fill()
        let suffix = scale == 1 ? "" : "@2x"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/KongPass.iconset/icon_\(size)x\(size)\(suffix).png"))
    }
}
