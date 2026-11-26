import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import AppKit

let args = CommandLine.arguments
let framesDir = args.count > 1 ? args[1] : "docs/frames"
let outVideo = args.count > 2 ? args[2] : "docs/demo.mp4"
let outLogo = args.count > 3 ? args[3] : "docs/aevumpay_logo.png"

func drawText(_ ctx: CGContext, text: String, rect: CGRect, fontSize: CGFloat, weight: NSFont.Weight, color: NSColor, align: NSTextAlignment = .center, mono: Bool = false) {
    let font: NSFont = mono ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: weight) : NSFont.systemFont(ofSize: fontSize, weight: weight)
    let para = NSMutableParagraphStyle()
    para.alignment = align
    para.lineBreakMode = .byWordWrapping
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSAttributedString(string: text, attributes: attrs).draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
}

// 1. Render 512x512 square Logo PNG
do {
    let s = 512
    guard let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError() }
    ctx.translateBy(x: 0, y: CGFloat(s)); ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(NSColor(red: 0.039, green: 0.055, blue: 0.102, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    ctx.setStrokeColor(NSColor(red: 0.078, green: 0.722, blue: 0.651, alpha: 0.45).cgColor)
    ctx.setLineWidth(6)
    ctx.stroke(CGRect(x: 26, y: 26, width: s - 52, height: s - 52))

    // Lightning bolt + stablecoin ring
    ctx.setStrokeColor(NSColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 0.9).cgColor)
    ctx.setLineWidth(12)
    ctx.strokeEllipse(in: CGRect(x: 106, y: 86, width: 300, height: 300))

    let bolt = CGMutablePath()
    bolt.move(to: CGPoint(x: 274, y: 126))
    bolt.addLine(to: CGPoint(x: 184, y: 248))
    bolt.addLine(to: CGPoint(x: 254, y: 248))
    bolt.addLine(to: CGPoint(x: 232, y: 348))
    bolt.addLine(to: CGPoint(x: 328, y: 222))
    bolt.addLine(to: CGPoint(x: 258, y: 222))
    bolt.closeSubpath()
    ctx.setFillColor(NSColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 1.0).cgColor)
    ctx.addPath(bolt); ctx.fillPath()

    drawText(ctx, text: "AEVUMPAY", rect: CGRect(x: 40, y: 408, width: 432, height: 52), fontSize: 38, weight: .bold, color: .white, mono: true)
    let url = URL(fileURLWithPath: outLogo)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { fatalError() }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError() }
    print("Rendered logo:", outLogo)
}

// 2. Render 1280x720 HD Demo Video
struct Slide { let img: String?; let badge: String; let title: String; let sub: String; let cap: String; let dur: Double }
let slides: [Slide] = [
    Slide(img: nil, badge: "AEVUM BUILDER CHALLENGE #1 · QDAY AEVUM TESTNET (CHAIN ID 44005)", title: "AevumPay", sub: "Gasless EIP-3009 tUSD8 Checkout Splitter, Programmable Milestone Escrow & Bounded AI-Agent Voucher Rail", cap: "Live AevumPayRouter 0xF7Cbd0ca...070B wired to tUSD8 0x4565...3483 · 9/9 Foundry (512 Fuzz Runs) · 3/3 Vitest", dur: 5.0),
    Slide(img: "\(framesDir)/01-checkout-live.png", badge: "01 · LIVE QDAY AEVUM (44005) RPC TELEMETRY & EIP-3009 TYPED-DATA BUILDER", title: "Direct FiatTokenV2.2 Integration — Zero Gas Required From Payers", sub: "Reads live QDay Aevum block height & tUSD8 supply while constructing front-run-proof receiveWithAuthorization payloads", cap: "Live Router: 0xF7Cbd0ca6c7A7360C9792fE3CE94656a4A01070B (Block #4,171,879) · TX 0x13f27fbf...23d5a7b", dur: 9.5),
    Slide(img: "\(framesDir)/02-settled-gasless.png", badge: "02 · ATOMIC 6-DECIMAL CHECKOUT & PARTNER SPLIT SETTLEMENT", title: "Settles Merchant + Affiliate Split in 1 Atomic Relayed Transaction", sub: "Payer holds 0.0000 tQDAY; AevumPayRouter enforces exact 6-decimal math, 30% max split cap & replay-proof nonces", cap: "settleInvoiceWithAuthorization() · Verified on-chain tusd8() & domainSeparator() on QDay Aevum 44005", dur: 9.5),
    Slide(img: "\(framesDir)/03-milestone-escrow.png", badge: "03 · PROGRAMMABLE MULTI-MILESTONE ESCROW WITH DISPUTE & AUTO-REFUND", title: "Gasless EIP-3009 Escrow Funding + Verifiable Deliverable Hash Releases", sub: "Staged payouts ($400 + $600 tUSD8) with on-chain deliverable anchoring, dispute lock, and 7-day auto-refund", cap: "fundEscrowWithAuthorization() -> releaseNextMilestone() -> refundExpiredEscrow() · Reentrancy-protected", dur: 9.5),
    Slide(img: "\(framesDir)/04-agent-vouchers-guardrails.png", badge: "04 · BOUNDED AI-AGENT MICRO-PAYMENT VOUCHERS & ON-CHAIN GUARDRAILS", title: "Autonomous Agents Spend Safely Under Per-Tx, Daily & Allowlist Caps", sub: "Approves $35 to OrbitRPC API; deterministically rejects $65 (> $50 cap) & RogueVendor (not allowlisted)", cap: "redeemAgentVoucher() enforces EIP-712 agent signature, UTC daily cap rollover & instant owner revoke", dur: 10.0),
    Slide(img: nil, badge: "AEVUMPAY · OPEN-SOURCE MIT · LIVE ON QDAY AEVUM TESTNET 44005", title: "Zero-Gas Stablecoin Rails for Humans & AI Agents.", sub: "9/9 Foundry Tests (512 Fuzz Runs, 0 Warnings) · 3/3 Vitest · Live QDay Aevum Router Deployed", cap: "GitHub: z121245017-ai/aevumpay  |  Live Console: z121245017-ai.github.io/aevumpay", dur: 5.0)
]

let w = 1280, h = 720, fps: Int32 = 30
func loadImg(_ p: String) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(s, 0, nil)
}

let outURL = URL(fileURLWithPath: outVideo)
try? FileManager.default.removeItem(at: outURL)
let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_600_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalKey: 60]
])
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h
])
writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
guard let pool = adaptor.pixelBufferPool else { fatalError() }

func makePB(_ sl: Slide) -> CVPixelBuffer {
    var pbOut: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut)
    let pb = pbOut!
    CVPixelBufferLockBaseAddress(pb, []); defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(NSColor(red: 0.031, green: 0.047, blue: 0.086, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setFillColor(NSColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 0.95).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: 4))
    ctx.setFillColor(NSColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 0.95).cgColor)
    ctx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: 4))

    let teal = NSColor(red: 0.369, green: 0.918, blue: 0.831, alpha: 1)
    let indigo = NSColor(red: 0.647, green: 0.706, blue: 0.988, alpha: 1)
    let whiteSoft = NSColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1)
    let muted = NSColor(red: 0.57, green: 0.65, blue: 0.75, alpha: 1)

    if let p = sl.img, let cg = loadImg(p) {
        drawText(ctx, text: sl.badge, rect: CGRect(x: 40, y: 18, width: 1200, height: 22), fontSize: 13, weight: .bold, color: indigo, mono: true)
        drawText(ctx, text: sl.title, rect: CGRect(x: 40, y: 42, width: 1200, height: 34), fontSize: 24, weight: .bold, color: whiteSoft)
        drawText(ctx, text: sl.sub, rect: CGRect(x: 50, y: 78, width: 1180, height: 26), fontSize: 14.5, weight: .regular, color: muted)

        let aspect = CGFloat(cg.width) / CGFloat(max(1, cg.height))
        let maxH: CGFloat = 516, maxW: CGFloat = 1140
        var dw = maxH * aspect, dh = maxH
        if dw > maxW { dw = maxW; dh = maxW / aspect }
        let fr = CGRect(x: (CGFloat(w) - dw) / 2, y: 114 + (maxH - dh) / 2, width: dw, height: dh)
        ctx.setStrokeColor(NSColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 0.55).cgColor)
        ctx.setLineWidth(1.5); ctx.stroke(fr.insetBy(dx: -6, dy: -6))
        ctx.saveGState(); ctx.translateBy(x: fr.origin.x, y: fr.origin.y + fr.size.height); ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high; ctx.draw(cg, in: CGRect(origin: .zero, size: fr.size)); ctx.restoreGState()

        ctx.setFillColor(NSColor(red: 0.055, green: 0.082, blue: 0.145, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 40, y: 650, width: 1200, height: 48))
        ctx.setStrokeColor(NSColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 0.55).cgColor)
        ctx.setLineWidth(1); ctx.stroke(CGRect(x: 40, y: 650, width: 1200, height: 48))
        drawText(ctx, text: sl.cap, rect: CGRect(x: 56, y: 663, width: 1168, height: 26), fontSize: 14.5, weight: .semibold, color: teal, mono: true)
    } else {
        let box = CGRect(x: 90, y: 140, width: 1100, height: 440)
        ctx.setFillColor(NSColor(red: 0.051, green: 0.078, blue: 0.130, alpha: 1).cgColor); ctx.fill(box)
        ctx.setStrokeColor(NSColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 0.65).cgColor); ctx.setLineWidth(2); ctx.stroke(box)
        drawText(ctx, text: sl.badge, rect: CGRect(x: 120, y: 196, width: 1040, height: 28), fontSize: 15, weight: .bold, color: indigo, mono: true)
        drawText(ctx, text: sl.title, rect: CGRect(x: 120, y: 252, width: 1040, height: 76), fontSize: 56, weight: .bold, color: whiteSoft)
        drawText(ctx, text: sl.sub, rect: CGRect(x: 130, y: 348, width: 1020, height: 72), fontSize: 21, weight: .medium, color: muted)
        drawText(ctx, text: sl.cap, rect: CGRect(x: 120, y: 468, width: 1040, height: 44), fontSize: 15.5, weight: .semibold, color: teal, mono: true)
    }
    return pb
}

var cur: Int64 = 0
for sl in slides {
    let pb = makePB(sl)
    let cnt = Int64(sl.dur * Double(fps))
    var off: Int64 = 0
    while off < cnt {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
        adaptor.append(pb, withPresentationTime: CMTime(value: cur + off, timescale: fps))
        off += 15
    }
    cur += cnt
}
while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
adaptor.append(makePB(slides.last!), withPresentationTime: CMTime(value: cur, timescale: fps))
input.markAsFinished()
let sem = DispatchSemaphore(value: 0); writer.finishWriting { sem.signal() }; sem.wait()
let bytes = (try FileManager.default.attributesOfItem(atPath: outVideo)[.size] as? Int64) ?? 0
print(String(format: "Rendered video: %@ (%.1fs, %lld bytes)", outVideo, Double(cur)/Double(fps), bytes))
