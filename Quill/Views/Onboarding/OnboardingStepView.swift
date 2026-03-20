import SwiftUI

struct OnboardingStepView<Content: View>: View {
    let systemImage: String
    let title: String
    let description: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: systemImage)
                .font(.system(size: 48))
                .foregroundStyle(.tint)

            Text(title)
                .font(.title2.weight(.bold))

            Text(description)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            content()

            Spacer()
        }
        .padding(30)
    }
}
