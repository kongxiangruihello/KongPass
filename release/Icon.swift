import AppKit
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let n = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let tile = NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844),xRadius:192,yRadius:192)
        let sky = NSColor(srgbRed:0.055,green:0.48,blue:1,alpha:1)
        let cobalt = NSColor(srgbRed:0.045,green:0.20,blue:0.85,alpha:1)
        let deep = NSColor(srgbRed:0.02,green:0.14,blue:0.68,alpha:1)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-13),blur:23,color:deep.withAlphaComponent(0.32).cgColor)
        deep.setFill()
        tile.fill()
        ctx.restoreGState()
        NSGradient(starting:cobalt,ending:sky)!.draw(in:tile,angle:108)
        ctx.saveGState()
        tile.addClip()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        tile.lineWidth = 12
        tile.stroke()
        ctx.restoreGState()
        // Draw the key as a single silhouette so the bow casts one clean shadow.
        ctx.saveGState()
        ctx.translateBy(x:512,y:512)
        ctx.rotate(by:.pi/4)
        let key = NSBezierPath()
        let join = CGFloat(173) - sqrt(CGFloat(185*185 - 61*61))
        key.move(to:NSPoint(x:join,y:61))
        key.appendArc(withCenter:NSPoint(x:173,y:0),radius:185,
            startAngle:180-asin(CGFloat(61)/185)*180/CGFloat.pi,
            endAngle:180+asin(CGFloat(61)/185)*180/CGFloat.pi,clockwise:true)
        for point in [NSPoint(x:-107,y:-61),NSPoint(x:-107,y:-121),NSPoint(x:-177,y:-121),
                      NSPoint(x:-177,y:-61),NSPoint(x:-231,y:-61),NSPoint(x:-231,y:-142),
                      NSPoint(x:-312,y:-142),NSPoint(x:-312,y:-61),NSPoint(x:-350,y:-61),
                      NSPoint(x:-350,y:12),NSPoint(x:-300,y:61)] { key.line(to:point) }
        key.close()
        key.appendOval(in:NSRect(x:135,y:-67,width:134,height:134))
        key.windingRule = .evenOdd
        key.lineJoinStyle = .round
        key.lineWidth = 12
        ctx.setShadow(offset:CGSize(width:0,height:-9),blur:14,color:deep.withAlphaComponent(0.6).cgColor)
        NSColor.white.setFill()
        key.fill()
        ctx.setShadow(offset:.zero,blur:0,color:nil)
        NSColor.white.setStroke()
        key.stroke()
        ctx.restoreGState()
        let suffix = scale == 1 ? "" : "@2x"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/KongPass.iconset/icon_\(size)x\(size)\(suffix).png"))
    }
}
