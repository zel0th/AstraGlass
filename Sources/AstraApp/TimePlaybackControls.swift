import SwiftUI

struct TimePlaybackControls: View {
    @ObservedObject var model: WorkspaceModel
    var body: some View {
        HStack(spacing: 5) {
            Button { model.startTimeAnimation(direction: -1) } label: {
                Image(systemName: "backward.fill")
            }.help(L10n.text("Анимация назад", "Play backward"))
                .accessibilityLabel(L10n.text("Анимация назад", "Play backward"))
                .disabled(!model.canAnimateTime || model.animationDirection == -1)
            Button { model.pauseTimeAnimation() } label: {
                Image(systemName: "pause.fill")
            }.help(L10n.text("Пауза анимации", "Pause animation"))
                .accessibilityLabel(L10n.text("Пауза анимации", "Pause animation"))
                .disabled(!model.isAnimatingTime)
            Button { model.startTimeAnimation(direction: 1) } label: {
                Image(systemName: "forward.fill")
            }.help(L10n.text("Анимация вперёд", "Play forward"))
                .accessibilityLabel(L10n.text("Анимация вперёд", "Play forward"))
                .disabled(!model.canAnimateTime || model.animationDirection == 1)
            Picker(L10n.text("Скорость анимации", "Playback speed"), selection: $model.animationSpeed) {
                ForEach(ChartAnimationSpeed.allCases) { speed in Text(speed.title).tag(speed) }
            }.labelsHidden().fixedSize()
        }.controlSize(.small)
    }
}
