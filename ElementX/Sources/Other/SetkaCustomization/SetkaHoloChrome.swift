//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Live iridescent motion. Each tap keeps the current angle and then
/// sweeps with a new speed, direction, hue and impulse.
struct SetkaHoloMotion: Equatable {
    var phase: Double
    var degreesPerSecond: Double
    var hue: Double
    var centerX: Double
    var centerY: Double
    var impulse: Double
    var anchor: TimeInterval

    static var initial: SetkaHoloMotion {
        SetkaHoloMotion(phase: 24,
                        degreesPerSecond: 34,
                        hue: 0.08,
                        centerX: 0.32,
                        centerY: 0.38,
                        impulse: 0,
                        anchor: Date.timeIntervalSinceReferenceDate)
    }

    func angle(at now: TimeInterval) -> Double {
        let elapsed = max(0, now - anchor)
        let kick = impulse * exp(-elapsed * 2.2)
        return phase + elapsed * degreesPerSecond + kick
    }

    func rerolled(now: TimeInterval = Date.timeIntervalSinceReferenceDate) -> SetkaHoloMotion {
        let direction: Double = Bool.random() ? 1 : -1
        return SetkaHoloMotion(phase: angle(at: now),
                               degreesPerSecond: direction * Double.random(in: 46...128),
                               hue: Double.random(in: 0..<1),
                               centerX: Double.random(in: 0.18...0.82),
                               centerY: Double.random(in: 0.18...0.82),
                               impulse: direction * Double.random(in: 110...280),
                               anchor: now)
    }
}

enum SetkaHoloPalette {
    private struct Sample {
        let red: Double
        let green: Double
        let blue: Double
    }

    private static let samples: [Sample] = [
        Sample(red: 1.000, green: 0.816, blue: 0.643),
        Sample(red: 0.992, green: 0.929, blue: 0.690),
        Sample(red: 0.780, green: 0.373, blue: 1.000),
        Sample(red: 0.118, green: 0.788, blue: 1.000),
        Sample(red: 0.212, green: 0.765, blue: 1.000),
        Sample(red: 0.290, green: 1.000, blue: 0.827),
        Sample(red: 0.125, green: 0.749, blue: 0.984),
        Sample(red: 1.000, green: 0.247, blue: 0.984),
        Sample(red: 1.000, green: 0.188, blue: 0.729)
    ]

    static func colors(hueShift: Double, dark: Bool) -> [Color] {
        samples.map { sample in
            let color = UIColor(red: sample.red, green: sample.green, blue: sample.blue, alpha: 1)
            var hue: CGFloat = 0
            var saturation: CGFloat = 0
            var brightness: CGFloat = 0
            var alpha: CGFloat = 0
            color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            let shifted = (Double(hue) + hueShift).truncatingRemainder(dividingBy: 1)
            let tunedSaturation = dark ? min(Double(saturation), 0.62) : Double(saturation)
            let tunedBrightness = dark ? min(Double(brightness) * 0.42, 0.48) : Double(brightness)
            return Color(hue: shifted, saturation: tunedSaturation, brightness: tunedBrightness)
        }
    }
}

struct SetkaHoloPlate: View {
    var motion: SetkaHoloMotion
    var cornerRadius: CGFloat = 16

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        SetkaHoloTimeline(motion: motion) { angle, colors, center in
            ZStack {
                shape.fill(RadialGradient(colors: baseColors, center: center, startRadius: 4, endRadius: 220))
                shape.fill(AngularGradient(colors: colors, center: center, angle: .degrees(angle)))
                    .blendMode(colorScheme == .dark ? .plusLighter : .overlay)
                    .opacity(colorScheme == .dark ? 0.9 : 1)
                shape.fill(LinearGradient(colors: [colors[2], colors[5].opacity(0.35), colors[7]],
                                          startPoint: .topLeading,
                                          endPoint: .bottomTrailing))
                    .blendMode(.softLight)
                shape.fill(RadialGradient(colors: [.white, .clear], center: center, startRadius: 0, endRadius: 120))
                    .blendMode(.plusLighter)
                    .opacity(colorScheme == .dark ? 0.18 : 0.28)
                shape.strokeBorder(LinearGradient(colors: strokeColors(colors),
                                                  startPoint: .top,
                                                  endPoint: .bottom),
                                   lineWidth: 0.5)
            }
        }
        .overlay {
            SetkaHoloNoise()
                .clipShape(shape)
                .blendMode(.softLight)
                .opacity(colorScheme == .dark ? 0.35 : 0.45)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.08), radius: 8, y: 3)
    }

    private var baseColors: [Color] {
        if colorScheme == .dark {
            [Color(red: 0.10, green: 0.09, blue: 0.14), Color(red: 0.05, green: 0.05, blue: 0.08)]
        } else {
            [Color(red: 0.95, green: 0.96, blue: 0.99), Color(red: 0.78, green: 0.83, blue: 0.93)]
        }
    }

    private func strokeColors(_ colors: [Color]) -> [Color] {
        if colorScheme == .dark {
            [Color.white.opacity(0.28), colors[3].opacity(0.35), Color.white.opacity(0.08)]
        } else {
            [Color.white.opacity(0.85), colors[3].opacity(0.35), Color.white.opacity(0.2)]
        }
    }
}

struct SetkaHoloRing: View {
    var motion: SetkaHoloMotion

    var body: some View {
        SetkaHoloTimeline(motion: motion, vivid: true) { angle, colors, _ in
            let gradient = AngularGradient(colors: colors + [colors[0]],
                                           center: .center,
                                           angle: .degrees(angle))
            ZStack {
                Circle()
                    .stroke(gradient, lineWidth: 5)
                    .opacity(0.95)
                    .blendMode(.plusLighter)
                Circle()
                    .stroke(gradient, lineWidth: 2.2)
                Circle()
                    .stroke(Color.white.opacity(0.85), lineWidth: 0.8)
                    .padding(1.2)
            }
        }
    }
}

/// Avatar used as the settings button: glass disc, iridescent ring, a new sweep on every tap.
struct SetkaSettingsAvatarButton<Avatar: View>: View {
    var isBadged = false
    var action: () -> Void
    @ViewBuilder var avatar: () -> Avatar

    @ObservedObject private var appServices = SetkaAppServices.shared
    @State private var motion = SetkaHoloMotion.initial

    /// Iridescent ring is a Сетка Плюс mark. Everyone else keeps the plain avatar.
    private var showsHoloRing: Bool {
        appServices.isPlusActive
    }

    var body: some View {
        Button {
            if showsHoloRing {
                motion = motion.rerolled()
            }
            action()
        } label: {
            label
                .overlayBadge(9, isBadged: isBadged)
        }
        .buttonStyle(SetkaHoloPressStyle())
        .accessibilityLabel(L10n.commonSettings)
        .accessibilityIdentifier(A11yIdentifiers.homeScreen.userAvatar)
    }

    @ViewBuilder
    private var label: some View {
        if showsHoloRing {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.72))
                    .padding(3)
                avatar()
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
                SetkaHoloRing(motion: motion)
                    .padding(1)
            }
            .frame(width: 38, height: 38)
        } else {
            avatar()
                .clipShape(Circle())
        }
    }
}

struct SetkaHoloPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? 0.08 : 0)
            .animation(.spring(response: 0.34, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

private struct SetkaHoloTimeline<Content: View>: View {
    var motion: SetkaHoloMotion
    var vivid = false
    @ViewBuilder var content: (Double, [Color], UnitPoint) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var callActive = SetkaCallRuntime.isActive
    @State private var scrolling = SetkaScrollMotion.isScrolling

    var body: some View {
        let center = UnitPoint(x: motion.centerX, y: motion.centerY)
        let colors = SetkaHoloPalette.colors(hueShift: motion.hue, dark: vivid ? false : colorScheme == .dark)
        let frozen = reduceMotion || scenePhase != .active || callActive || scrolling
        Group {
            if frozen {
                content(motion.phase, colors, center)
            } else {
                SwiftUI.TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                    let angle = motion.angle(at: timeline.date.timeIntervalSinceReferenceDate)
                    content(angle, colors, center)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SetkaCallRuntime.didChange)) { _ in
            callActive = SetkaCallRuntime.isActive
        }
        .onReceive(NotificationCenter.default.publisher(for: SetkaScrollMotion.didChange)) { _ in
            scrolling = SetkaScrollMotion.isScrolling
        }
    }
}

private struct SetkaHoloNoise: View {
    var body: some View {
        Canvas { context, size in
            var rng = SetkaHoloRNG(seed: 0x5E7A_C0DE)
            let count = min(420, Int(size.width * size.height / 14))
            for _ in 0..<count {
                let x = CGFloat(rng.nextUnit()) * size.width
                let y = CGFloat(rng.nextUnit()) * size.height
                let alpha = 0.15 + rng.nextUnit() * 0.7
                let dot = CGRect(x: x, y: y, width: 1.3, height: 1.3)
                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(alpha)))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct SetkaHoloRNG {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func nextUnit() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
}

struct SetkaHoloChrome_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 28) {
            SetkaSettingsAvatarButton(isBadged: true, action: { }, avatar: {
                Circle().fill(Color.gray)
            })
            SetkaHoloPlate(motion: .initial)
                .frame(height: 72)
                .overlay {
                    HStack(spacing: 8) {
                        Text("❤️")
                        Spacer()
                        Text("Быстрая реакция")
                            .foregroundStyle(Color.black.opacity(0.82))
                    }
                    .padding(.horizontal, 16)
                }
        }
        .padding(24)
        .background(Color.black)
    }
}
