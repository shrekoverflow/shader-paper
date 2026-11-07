import Metal
import MetalFX
import Foundation

/// ARES already produces tone-mapped linear color. Keep both MetalFX surfaces
/// linear half-float; the existing display pass performs the sRGB conversion.
final class SpatialUpscaling {
    typealias ScalerFactory = (MTLFXSpatialScalerDescriptor, MTLDevice) -> MTLFXSpatialScaler?

    static func makeScaler(_ descriptor: MTLFXSpatialScalerDescriptor, _ device: MTLDevice) -> MTLFXSpatialScaler? {
        guard MTLFXSpatialScalerDescriptor.supportsDevice(device) else { return nil }
        return descriptor.makeSpatialScaler(device: device)
    }

    let input: MTLTexture
    let output: MTLTexture
    private let scaler: MTLFXSpatialScaler

    init?(device: MTLDevice, inputSize: CGSize, outputSize: CGSize,
          makeScaler: ScalerFactory = SpatialUpscaling.makeScaler) {
        let descriptor = MTLFXSpatialScalerDescriptor()
        descriptor.inputWidth = Int(inputSize.width)
        descriptor.inputHeight = Int(inputSize.height)
        descriptor.outputWidth = Int(outputSize.width)
        descriptor.outputHeight = Int(outputSize.height)
        descriptor.colorTextureFormat = .rgba16Float
        descriptor.outputTextureFormat = .rgba16Float
        descriptor.colorProcessingMode = .linear
        guard let scaler = makeScaler(descriptor, device) else { return nil }
        func texture(_ width: Int, _ height: Int, _ usage: MTLTextureUsage) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                width: width, height: height, mipmapped: false)
            d.storageMode = .private
            d.usage = usage
            return device.makeTexture(descriptor: d)
        }
        guard let input = texture(descriptor.inputWidth, descriptor.inputHeight,
                                  scaler.colorTextureUsage.union([.renderTarget, .shaderRead])),
              let output = texture(descriptor.outputWidth, descriptor.outputHeight,
                                   scaler.outputTextureUsage.union(.shaderRead)) else { return nil }
        self.scaler = scaler; self.input = input; self.output = output
        scaler.inputContentWidth = descriptor.inputWidth
        scaler.inputContentHeight = descriptor.inputHeight
        scaler.colorTexture = input
        scaler.outputTexture = output
    }

    func encode(commandBuffer: MTLCommandBuffer) {
        scaler.encode(commandBuffer: commandBuffer)
    }
}
