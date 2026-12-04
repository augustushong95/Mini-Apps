import SwiftUI

/// Mochi's little world behind it: a sky that turns to night after the
/// wind-down time, soft hills and a patch of grass to sit on.
struct HabitatView<Content: View>: View {
    var isNight: Bool
    @ViewBuilder var content: Content

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: isNight
                    ? [Color(Palette.nightSkyTop), Color(Palette.nightSkyBottom)]
                    : [Color(Palette.daySkyTop), Color(Palette.daySkyBottom)],
                startPoint: .top,
                endPoint: .bottom
            )

            if isNight {
                StarField()
                    .transition(.opacity)
            } else {
                Clouds()
                    .transition(.opacity)
            }

            Hills(isNight: isNight)
            content
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card + 2, style: .continuous))
        .animation(.easeInOut(duration: 0.8), value: isNight)
    }
}

private struct Hills: View {
    var isNight: Bool

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .bottom) {
                Ellipse()
                    .fill(isNight ? Color(hex: 0x3B4A6B) : Color(Palette.grassDark).opacity(0.65))
                    .frame(width: w * 0.9, height: h * 0.42)
                    .offset(x: -w * 0.32, y: h * 0.2)
                Ellipse()
                    .fill(isNight ? Color(hex: 0x34425F) : Color(Palette.grassDark).opacity(0.5))
                    .frame(width: w * 0.85, height: h * 0.38)
                    .offset(x: w * 0.36, y: h * 0.2)
                Ellipse()
                    .fill(isNight ? Color(hex: 0x445A7A) : Color(Palette.grass))
                    .frame(width: w * 1.5, height: h * 0.4)
                    .offset(y: h * 0.24)
            }
            .frame(width: w, height: h, alignment: .bottom)
        }
        .allowsHitTesting(false)
    }
}

private struct Clouds: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            if reduceMotion {
                staticClouds(width: w, height: h, drift: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    staticClouds(width: w, height: h, drift: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Two clouds drifting across the sky at their own speeds; each loops
    /// back in from the left after leaving the right edge.
    @ViewBuilder
    private func staticClouds(width w: CGFloat, height h: CGFloat, drift t: TimeInterval) -> some View {
        let x1 = w * (loop(t, period: 95) * 1.3 - 0.15)
        let x2 = w * (loop(t + 40, period: 130) * 1.3 - 0.15)
        ZStack {
            Cloud().frame(width: 58, height: 20).position(x: x1, y: h * 0.46)
            Cloud().frame(width: 42, height: 15).position(x: x2, y: h * 0.6).opacity(0.8)
        }
    }

    /// Time as a 0…1 loop within `period` seconds.
    private func loop(_ t: TimeInterval, period: TimeInterval) -> CGFloat {
        CGFloat((t / period).truncatingRemainder(dividingBy: 1))
    }
}

private struct Cloud: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack {
                Capsule().frame(width: w, height: h * 0.62).offset(y: h * 0.19)
                Circle().frame(width: h * 0.78).offset(x: -w * 0.14, y: -h * 0.02)
                Circle().frame(width: h * 0.95).offset(x: w * 0.1, y: -h * 0.08)
            }
            .frame(width: w, height: h)
            .foregroundStyle(.white.opacity(0.85))
        }
    }
}

private struct StarField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// x, y and size of each star, then its twinkle rate and phase.
    private static let stars: [(CGFloat, CGFloat, CGFloat)] = [
        (0.08, 0.12, 2.2), (0.18, 0.3, 1.4), (0.27, 0.08, 1.8), (0.4, 0.22, 1.2), (0.52, 0.06, 2.0),
        (0.63, 0.28, 1.5), (0.72, 0.1, 2.4), (0.84, 0.24, 1.3), (0.93, 0.08, 1.8), (0.34, 0.38, 1.1),
        (0.78, 0.4, 1.2), (0.12, 0.44, 1.0),
    ]

    var body: some View {
        GeometryReader { proxy in
            if reduceMotion {
                field(width: proxy.size.width, height: proxy.size.height, time: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 15)) { timeline in
                    field(width: proxy.size.width, height: proxy.size.height, time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Stars twinkling at their own rates; the moon's glow breathes slowly.
    @ViewBuilder
    private func field(width w: CGFloat, height h: CGFloat, time t: TimeInterval) -> some View {
        ZStack {
            ForEach(Self.stars.indices, id: \.self) { index in
                let star = Self.stars[index]
                let phase = Double(index) * 1.7
                let rate = 0.6 + Double(index % 5) * 0.25
                Circle()
                    .fill(.white.opacity(0.25 + 0.6 * abs(sin(t * rate + phase))))
                    .frame(width: star.2 * 1.4, height: star.2 * 1.4)
                    .position(x: w * star.0, y: h * star.1)
            }
            Circle()
                .fill(Color(hex: 0xFFE9A8).opacity(0.16 + 0.08 * abs(sin(t * 0.5))))
                .frame(width: 34, height: 34)
                .position(x: w * 0.86, y: h * 0.2)
            Image(systemName: "moon.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color(hex: 0xFFE9A8))
                .position(x: w * 0.86, y: h * 0.2)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(NSColor(hex: hex))
    }
}
