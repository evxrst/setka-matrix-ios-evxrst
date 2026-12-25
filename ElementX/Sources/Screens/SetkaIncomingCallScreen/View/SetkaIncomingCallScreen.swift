//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Lottie
import SwiftUI

/// In-app incoming call: a circle that opens into a top banner, with a ringtone.
/// CallKit stays for when the app is backgrounded or the phone is locked.
struct SetkaIncomingCallScreen: View {
    @Bindable var context: SetkaIncomingCallViewModel.Context
    @State private var expanded = false
    @State private var ringtone = SetkaIncomingCallRingtone()

    var body: some View {
        SetkaIncomingCallHitPassthrough()
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                banner
                    .padding(.top, 8)
                    .padding(.horizontal, 10)
            }
            .onAppear {
                ringtone.start()
                withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) {
                    expanded = true
                }
            }
            .onDisappear {
                ringtone.stop()
            }
    }

    private var banner: some View {
        GeometryReader { geo in
            let width = expanded ? geo.size.width : 68
            bannerContent
                .frame(width: width, height: 72)
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(height: 88)
    }

    private var bannerContent: some View {
        HStack(spacing: expanded ? 10 : 0) {
            avatar
            if expanded {
                labels
                Spacer(minLength: 4)
                SetkaRingingPhoneLottie()
                    .frame(width: 36, height: 36)
                actionButton(symbol: "phone.down.fill", color: Color.red) {
                    context.send(viewAction: .decline)
                }
                actionButton(symbol: "phone.fill", color: Color.green) {
                    context.send(viewAction: .accept)
                }
            }
        }
        .padding(.horizontal, expanded ? 10 : 0)
    }

    private var avatar: some View {
        RoomAvatarImage(avatar: context.viewState.avatar,
                        avatarSize: .custom(52),
                        mediaProvider: context.mediaProvider)
            .frame(width: 52, height: 52)
            .clipShape(Circle())
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(context.viewState.roomName)
                .font(.compound.bodyLGSemibold)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(context.viewState.isVoiceCall ? "Входящий звонок" : "Входящий видеозвонок")
                .font(.compound.bodySM)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func actionButton(symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Phone that rocks, used on the incoming-call banner.
struct SetkaRingingPhoneLottie: View {
    var body: some View {
        if let animation = try? LottieAnimation.from(data: Data(Self.json.utf8)) {
            LottieView(animation: animation)
                .playing(loopMode: .loop)
                .animationSpeed(1.15)
        } else {
            Image(systemName: "phone.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.green)
                .symbolEffect(.pulse, options: .repeating)
        }
    }

    /// Minimal Lottie: a rounded handset rocking left and right.
    private static let json = """
    {"v":"5.7.4","fr":30,"ip":0,"op":36,"w":64,"h":64,"nm":"phone","ddd":0,"assets":[],
    "layers":[{"ddd":0,"ind":1,"ty":4,"nm":"handset","sr":1,
    "ks":{"o":{"a":0,"k":100},"r":{"a":1,"k":[
    {"t":0,"s":[-16],"i":{"x":[0.6],"y":[1]},"o":{"x":[0.4],"y":[0]}},
    {"t":6,"s":[16],"i":{"x":[0.6],"y":[1]},"o":{"x":[0.4],"y":[0]}},
    {"t":12,"s":[-16],"i":{"x":[0.6],"y":[1]},"o":{"x":[0.4],"y":[0]}},
    {"t":18,"s":[16],"i":{"x":[0.6],"y":[1]},"o":{"x":[0.4],"y":[0]}},
    {"t":24,"s":[-8],"i":{"x":[0.6],"y":[1]},"o":{"x":[0.4],"y":[0]}},
    {"t":36,"s":[0]}]},
    "p":{"a":0,"k":[32,34,0]},"a":{"a":0,"k":[0,0,0]},"s":{"a":0,"k":[100,100,100]}},
    "ao":0,"shapes":[{"ty":"gr","it":[
    {"ty":"rc","d":1,"s":{"a":0,"k":[22,36]},"p":{"a":0,"k":[0,0]},"r":{"a":0,"k":8},"nm":"body"},
    {"ty":"st","c":{"a":0,"k":[0.18,0.72,0.38,1]},"o":{"a":0,"k":100},"w":{"a":0,"k":4},"nm":"stroke"},
    {"ty":"tr","p":{"a":0,"k":[0,0]},"a":{"a":0,"k":[0,0]},"s":{"a":0,"k":[100,100]},"r":{"a":0,"k":-28},
    "o":{"a":0,"k":100},"sk":{"a":0,"k":0},"sa":{"a":0,"k":0}}],"nm":"g","np":2}],
    "ip":0,"op":36,"st":0,"bm":0}]}
    """
}

/// Soft ring behind an avatar while a direct call is still waiting for the other person.
struct SetkaWaitingPulseLottie: View {
    var body: some View {
        if let animation = try? LottieAnimation.from(data: Data(Self.json.utf8)) {
            LottieView(animation: animation)
                .playing(loopMode: .loop)
        }
    }

    private static let json = """
    {"v":"5.7.4","fr":30,"ip":0,"op":45,"w":200,"h":200,"nm":"pulse","ddd":0,"assets":[],
    "layers":[{"ddd":0,"ind":1,"ty":4,"nm":"ring","sr":1,
    "ks":{"o":{"a":1,"k":[{"t":0,"s":[70],"i":{"x":[0.5],"y":[1]},"o":{"x":[0.5],"y":[0]}},{"t":45,"s":[0]}]},
    "r":{"a":0,"k":0},"p":{"a":0,"k":[100,100,0]},"a":{"a":0,"k":[0,0,0]},
    "s":{"a":1,"k":[{"t":0,"s":[70,70,100],"i":{"x":[0.4],"y":[1]},"o":{"x":[0.2],"y":[0]}},{"t":45,"s":[130,130,100]}]}},
    "ao":0,"shapes":[{"ty":"gr","it":[
    {"ty":"el","d":1,"s":{"a":0,"k":[120,120]},"p":{"a":0,"k":[0,0]},"nm":"e"},
    {"ty":"st","c":{"a":0,"k":[1,1,1,1]},"o":{"a":0,"k":100},"w":{"a":0,"k":6},"nm":"stroke"},
    {"ty":"tr","p":{"a":0,"k":[0,0]},"a":{"a":0,"k":[0,0]},"s":{"a":0,"k":[100,100]},"r":{"a":0,"k":0},
    "o":{"a":0,"k":100},"sk":{"a":0,"k":0},"sa":{"a":0,"k":0}}],"nm":"g","np":2}],
    "ip":0,"op":45,"st":0,"bm":0}]}
    """
}

private struct SetkaIncomingCallHitPassthrough: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        PassthroughView()
    }

    func updateUIView(_ uiView: UIView, context: Context) { }

    final class PassthroughView: UIView {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            nil
        }
    }
}

/// Two short tones, then a pause, looped. Plays over the silent switch like a phone call.
private struct SetkaIncomingCallRingtone {
    private var player: AVAudioPlayer?

    mutating func start() {
        guard player == nil, let url = Self.toneFile() else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = -1
        player?.volume = 1
        player?.play()
    }

    mutating func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func toneFile() -> URL? {
        let rate = 22050
        let burst = Int(Double(rate) * 0.32)
        let gap = Int(Double(rate) * 0.16)
        let rest = Int(Double(rate) * 1.5)
        var samples = [Int16](repeating: 0, count: burst + gap + burst + rest)
        fill(&samples, start: 0, length: burst, rate: rate)
        fill(&samples, start: burst + gap, length: burst, rate: rate)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("setka-incoming-ring.wav")
        guard let data = wavData(samples: samples, rate: rate) else { return nil }
        try? data.write(to: url, options: .atomic)
        return url
    }

    private static func fill(_ samples: inout [Int16], start: Int, length: Int, rate: Int) {
        for index in 0..<length {
            let time = Double(index) / Double(rate)
            let edge = min(1, Double(index) / 180, Double(length - index) / 180)
            let wave = sin(2 * .pi * 480 * time) * 0.45 + sin(2 * .pi * 620 * time) * 0.35
            samples[start + index] = Int16(wave * edge * 30000)
        }
    }

    private static func wavData(samples: [Int16], rate: Int) -> Data? {
        var data = Data()
        let pcm = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        let chunk = UInt32(36 + pcm.count)
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        data.append(little(chunk))
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45, 0x66, 0x6D, 0x74, 0x20])
        data.append(little(UInt32(16)))
        data.append(little(UInt16(1)))
        data.append(little(UInt16(1)))
        data.append(little(UInt32(rate)))
        data.append(little(UInt32(rate * 2)))
        data.append(little(UInt16(2)))
        data.append(little(UInt16(16)))
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        data.append(little(UInt32(pcm.count)))
        data.append(pcm)
        return data
    }

    private static func little<T: FixedWidthInteger>(_ value: T) -> Data {
        var little = value.littleEndian
        return Data(bytes: &little, count: MemoryLayout<T>.size)
    }
}
