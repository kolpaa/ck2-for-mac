import SwiftUI

struct GameScreen: View {
    @ObservedObject var model: PreviewModel

    var body: some View {
        GeometryReader { area in
            if let scenes = model.scenes {
                let size = area.size
                let zoom = size.width / Double(model.value.width) * model.value.scale
                if model.example == .map {
                    let layers = scenes.gameplay.layers(in: model.value.space, showCharacter: model.showCharacter)
                    Image(decorative: scenes.gameplay.map, scale: 1)
                        .resizable().interpolation(.high).scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .overlay(alignment: .topLeading) {
                            ZStack(alignment: .topLeading) {
                                ForEach(layers.indices, id: \.self) { index in
                                    let layer = layers[index]
                                    Image(decorative: layer.image, scale: 1)
                                        .resizable().interpolation(.high)
                                        .frame(width: layer.frame.width * zoom, height: layer.frame.height * zoom)
                                        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                                        .offset(x: layer.frame.minX * zoom, y: layer.frame.minY * zoom)
                                }
                            }
                            .frame(width: size.width, height: size.height, alignment: .topLeading)
                        }
                        .clipped()
                        .accessibilityLabel(model.showCharacter ? "Normandy map with character window" : "Normandy map")
                } else if let image = model.panel, let frame = model.example.dialogFrame {
                    ZStack {
                        Image(decorative: scenes.backdrop, scale: 1)
                            .resizable().scaledToFill().frame(width: size.width, height: size.height)
                            .clipped().brightness(-0.09)
                        Image(decorative: image, scale: 1)
                            .resizable().interpolation(.high)
                            .frame(width: frame.width * zoom, height: frame.height * zoom)
                            .shadow(color: .black.opacity(0.55), radius: 5, y: 3)
                            .offset(x: frame.midX * zoom, y: frame.midY * zoom)
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .accessibilityLabel("\(model.example.rawValue) at \(model.value.summary)")
                }
            }
        }
        .aspectRatio(CGFloat(model.value.width)/CGFloat(model.value.height), contentMode: .fit)
    }
}
