import SwiftUI

struct LaunchSplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        ZStack {
            Color(hex: "18385B").ignoresSafeArea()

            ZStack {
                Image("LaunchMarkV2")
                    .resizable()
                    .scaledToFit()
                    .frame(
                        width: revealed ? 96 : 132,
                        height: revealed ? 96 : 132
                    )
                    .offset(y: revealed ? -36 : 0)

                VStack(spacing: 6) {
                    Text("app.name")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("launch.subtitle")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.72))
                }
                .offset(y: 62)
                .opacity(revealed ? 1 : 0)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("launch.splash")
        .onAppear {
            if reduceMotion {
                revealed = true
            } else {
                withAnimation(.easeOut(duration: 0.48)) {
                    revealed = true
                }
            }
        }
    }
}
