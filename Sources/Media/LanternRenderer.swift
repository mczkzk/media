import Metal
import MetalPerformanceShaders
import simd

/// Draws one frame of the lantern. What is in it and when is up to `Lantern`.
final class LanternRenderer: @unchecked Sendable {
    /// The same as in LanternShaders, field by field.
    struct Scene {
        var camera = matrix_identity_float4x4
        var slope = SIMD2<Float>(1, 1), sway = SIMD2<Float>(0, 0)
        var time: Float = 0, flame: Float = 1, turn: Float = 0, pixels: Float = 1
    }

    /// Width is an angle.
    struct Panel { var angle, y, width, height, shown, seed: Float }

    /// `place` is where its middle is, and how far it leans. `comes` is 1 for the photo that comes, 0 for the one that goes and -1 for none.
    struct Print { var place: SIMD4<Float>, size: SIMD2<Float>, change, comes, light, seed: Float }

    /// A photo, and the one that turns into it. Without a texture that one is the flame.
    struct Pair { var old, new: Print, before: MTLTexture?, after: MTLTexture }

    static let radius: Float = 9
    static let drawableFormat = MTLPixelFormat.bgra8Unorm_srgb
    /// Half the angle of sight from top to bottom.
    private static let slope = tan(Float.pi * 25 / 180)
    private static let sceneFormat = MTLPixelFormat.rgba16Float

    let device: MTLDevice
    private let commands: MTLCommandQueue
    private let paper, wall, print, spark, dust, bright, finish: MTLRenderPipelineState
    private var scene, small, blurred: MTLTexture?
    private var blur: MPSImageGaussianBlur?

    init?(device: MTLDevice) throws {
        guard let commands = device.makeCommandQueue() else { return nil }
        self.device = device
        self.commands = commands
        let library = try device.makeLibrary(source: LanternShaders.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat = Self.sceneFormat, blends: Bool = false) throws -> MTLRenderPipelineState {
            let about = MTLRenderPipelineDescriptor()
            about.vertexFunction = library.makeFunction(name: vertex)
            about.fragmentFunction = library.makeFunction(name: fragment)
            let target = about.colorAttachments[0]!
            target.pixelFormat = format
            target.isBlendingEnabled = blends
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: about)
        }
        paper = try pipeline("full", "paper")
        wall = try pipeline("onWall", "wall", blends: true)
        print = try pipeline("onPrint", "print", blends: true)
        spark = try pipeline("spark", "sparkle", blends: true)
        dust = try pipeline("dust", "sparkle", blends: true)
        bright = try pipeline("full", "bright")
        finish = try pipeline("full", "finish", Self.drawableFormat)
    }

    /// Ready to be drawn at any size. May be called on any thread.
    func texture(of image: CGImage) -> MTLTexture? {
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: image.width, height: image.height, mipmapped: true)
        about.usage = .shaderRead
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let texture = device.makeTexture(descriptor: about), let buffer = commands.makeCommandBuffer(), let copy = buffer.makeBlitCommandEncoder() else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: data, bytesPerRow: image.width * 4)
        copy.generateMipmaps(for: texture)
        copy.endEncoding()
        buffer.commit()
        return texture
    }

    /// The camera for a picture of this size, with the eye a little off the middle.
    static func aim(_ scene: inout Scene, width: Int, height: Int) {
        let slope = Self.slope, aspect = Float(width) / Float(max(1, height)), near: Float = 0.05, far: Float = 40
        scene.slope = [slope * aspect, slope]
        scene.pixels = Float(height) / (2 * slope)
        let lens = simd_float4x4(columns: ([1 / (slope * aspect), 0, 0, 0], [0, 1 / slope, 0, 0], [0, 0, far / (near - far), -1], [0, 0, far * near / (near - far), 0]))
        var eye = matrix_identity_float4x4
        eye.columns.3 = [-scene.sway.x, -scene.sway.y, 0, 1]
        scene.camera = lens * eye
    }

    private func makeTargets(width: Int, height: Int) {
        guard scene?.width != width || scene?.height != height else { return }
        func target(_ width: Int, _ height: Int, _ usage: MTLTextureUsage) -> MTLTexture? {
            let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.sceneFormat, width: max(1, width), height: max(1, height), mipmapped: false)
            about.usage = usage
            about.storageMode = .private
            return device.makeTexture(descriptor: about)
        }
        scene = target(width, height, [.renderTarget, .shaderRead])
        small = target(width / 4, height / 4, [.renderTarget, .shaderRead])
        blurred = target(width / 4, height / 4, [.shaderWrite, .shaderRead])
        blur = MPSImageGaussianBlur(device: device, sigma: Float(height) / 130)
    }

    func draw(_ values: Scene, panels: [(Panel, MTLTexture)], pairs: [Pair], into target: MTLTexture, finishing: (MTLCommandBuffer) -> Void) {
        makeTargets(width: target.width, height: target.height)
        guard let scene, let small, let blurred, let buffer = commands.makeCommandBuffer() else { return }
        var values = values
        func pass(_ texture: MTLTexture, _ work: (MTLRenderCommandEncoder) -> Void) {
            let about = MTLRenderPassDescriptor()
            about.colorAttachments[0].texture = texture
            about.colorAttachments[0].loadAction = .dontCare
            about.colorAttachments[0].storeAction = .store
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: about) else { return }
            encoder.setVertexBytes(&values, length: MemoryLayout<Scene>.stride, index: 0)
            encoder.setFragmentBytes(&values, length: MemoryLayout<Scene>.stride, index: 0)
            work(encoder)
            encoder.endEncoding()
        }
        pass(scene) { encoder in
            encoder.setRenderPipelineState(paper)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.setRenderPipelineState(wall)
            for (panel, texture) in panels {
                var panel = panel
                encoder.setVertexBytes(&panel, length: MemoryLayout<Panel>.stride, index: 1)
                encoder.setFragmentBytes(&panel, length: MemoryLayout<Panel>.stride, index: 1)
                encoder.setFragmentTexture(texture, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 34)
            }
            for pair in pairs {
                encoder.setRenderPipelineState(print)
                for (about, texture) in [(pair.old, pair.before), (pair.new, pair.after)] {
                    guard let texture, about.comes > 0 || about.change < 1 else { continue }
                    var about = about
                    encoder.setVertexBytes(&about, length: MemoryLayout<Print>.stride, index: 1)
                    encoder.setFragmentBytes(&about, length: MemoryLayout<Print>.stride, index: 1)
                    encoder.setFragmentTexture(texture, index: 0)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                }
            }
            encoder.setRenderPipelineState(spark)
            for pair in pairs where pair.new.change < 1 {
                var old = pair.old, new = pair.new, grid = SIMD2<UInt32>(390, 260)
                encoder.setVertexBytes(&old, length: MemoryLayout<Print>.stride, index: 1)
                encoder.setVertexBytes(&new, length: MemoryLayout<Print>.stride, index: 2)
                encoder.setVertexBytes(&grid, length: MemoryLayout.size(ofValue: grid), index: 3)
                encoder.setVertexTexture(pair.before ?? pair.after, index: 0)
                encoder.setVertexTexture(pair.after, index: 1)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Int(grid.x * grid.y))
            }
            encoder.setRenderPipelineState(dust)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 260)
        }
        pass(small) { encoder in
            encoder.setRenderPipelineState(bright)
            encoder.setFragmentTexture(scene, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        blur?.encode(commandBuffer: buffer, sourceTexture: small, destinationTexture: blurred)
        pass(target) { encoder in
            encoder.setRenderPipelineState(finish)
            encoder.setFragmentTexture(scene, index: 0)
            encoder.setFragmentTexture(blurred, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        finishing(buffer)
        buffer.commit()
    }
}
