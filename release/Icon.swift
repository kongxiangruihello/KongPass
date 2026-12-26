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
        let gold = NSColor(red:1,green:0.85,blue:0.56,alpha:1)
        let ivory = NSColor(red:1,green:0.97,blue:0.83,alpha:1)
        ctx.saveGState()
        tile.addClip()
        for layer in 0...2 {
            let ridge = NSBezierPath()
            ridge.move(to:NSPoint(x:70,y:60))
            for x in stride(from:70,through:960,by:5) {
                let a = CGFloat(x)/1024
                let h = CGFloat(380 - layer*80) + 82*cos(8*a + CGFloat(layer)*2)
                ridge.line(to:NSPoint(x:CGFloat(x),y:h+25*sin(19*a)))
            }
            ridge.line(to:NSPoint(x:960,y:60))
            ridge.close()
            NSColor(red:0.01,green:0.1,blue:0.16,alpha:0.34).setFill()
            ridge.fill()
        }
        ctx.restoreGState()
        if n >= 64 {
            gold.withAlphaComponent(0.58).setStroke()
            let edge = NSBezierPath(roundedRect:NSRect(x:120,y:120,width:784,height:784),xRadius:169,yRadius:169)
            edge.lineWidth = 8
            edge.stroke()
        }
        let arch = NSBezierPath(roundedRect:NSRect(x:348,y:418,width:328,height:372),xRadius:164,yRadius:164)
        ivory.setStroke()
        arch.lineWidth = 72
        arch.stroke()
        let plate = NSBezierPath(roundedRect:NSRect(x:245,y:224,width:534,height:365),xRadius:88,yRadius:88)
        NSGradient(starting:gold,ending:ivory)!.draw(in:plate,angle:90)
        NSColor(red:0.025,green:0.2,blue:0.23,alpha:1).setFill()
        NSBezierPath(ovalIn:NSRect(x:446,y:389,width:132,height:132)).fill()
        NSBezierPath(roundedRect:NSRect(x:477,y:295,width:70,height:145),xRadius:26,yRadius:26).fill()
        let suffix = scale == 1 ? "" : "@2x"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/KongPass.iconset/icon_\(size)x\(size)\(suffix).png"))
    }
}
