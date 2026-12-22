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
        NSColor.white.set()
        let ring = NSBezierPath(ovalIn:NSRect(x:243,y:243,width:538,height:538))
        ring.lineWidth = 48
        ring.stroke()
        NSBezierPath(ovalIn:NSRect(x:415,y:476,width:194,height:194)).fill()
        NSBezierPath(roundedRect:NSRect(x:470,y:355,width:84,height:165),xRadius:30,yRadius:30).fill()
        let suffix = scale == 1 ? "" : "@2x"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/KongPass.iconset/icon_\(size)x\(size)\(suffix).png"))
    }
}
