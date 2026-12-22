import SwiftUI
import ProfileCore

/// The mood shown by the face. The assistant never writes text for it: only the face changes.
enum AvatarMood {
    /// The face the person chose.
    case normal
    /// A big smile (encouragement, a stage reached).
    case cheer
    /// Calm closed eyes (rest).
    case rest
}

/// The assistant's face: a small original character drawn in code from the choices of the person
/// (body shape, colour, face, accessory). Decorative by default (the screens write the name and the role);
/// with `describes` it is one VoiceOver element that says which character it is.
struct AssistantAvatar: View {
    let look: AssistantLook
    var name: String?
    var size: CGFloat = 36
    var mood: AvatarMood = .normal
    var describes = false

    private var face: AvatarFace {
        switch mood {
        case .normal: return look.face
        case .cheer: return .joy
        case .rest: return .calm
        }
    }

    /// Vertical centre of the face, per body (the point of a drop and the bumps of a cloud sit higher).
    private var faceY: CGFloat {
        switch look.shape {
        case .circle, .squircle: return 0.54
        case .drop: return 0.62
        case .cloud: return 0.6
        }
    }

    var body: some View {
        ZStack {
            bodyShape(look.shape)
            faceView
            accessoryView
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(!describes)
        .accessibilityLabel(Text("avatar.a11y \(AssistantName.display(name))"))
    }

    // MARK: Body

    @ViewBuilder
    private func bodyShape(_ shape: AvatarShape) -> some View {
        let fill = DSColor.avatar(look.color)
        switch shape {
        case .circle:
            Circle().fill(fill)
        case .squircle:
            RoundedRectangle(cornerRadius: size * 0.34, style: .continuous).fill(fill)
        case .drop:
            DropShape().fill(fill)
        case .cloud:
            CloudShape().fill(fill).padding(.vertical, size * 0.06)
        }
    }

    // MARK: Face

    private var faceView: some View {
        let eyeY = faceY - 0.06
        let mouthY = faceY + 0.1
        return ZStack {
            // Soft cheeks.
            Circle().fill(DSColor.avatarBlush.opacity(0.35)).frame(width: size * 0.13, height: size * 0.13)
                .position(x: size * 0.24, y: size * (faceY + 0.06))
            Circle().fill(DSColor.avatarBlush.opacity(0.35)).frame(width: size * 0.13, height: size * 0.13)
                .position(x: size * 0.76, y: size * (faceY + 0.06))
            switch face {
            case .smile:
                dot(x: 0.34, y: eyeY)
                dot(x: 0.66, y: eyeY)
                smile(y: mouthY, width: 0.2, bend: 1.2)
            case .calm:
                closedEye(x: 0.34, y: eyeY, bend: 1.2)
                closedEye(x: 0.66, y: eyeY, bend: 1.2)
                smile(y: mouthY, width: 0.1, bend: 0.8)
            case .joy:
                closedEye(x: 0.34, y: eyeY, bend: -1.4)
                closedEye(x: 0.66, y: eyeY, bend: -1.4)
                OpenMouthShape()
                    .fill(DSColor.avatarInk)
                    .frame(width: size * 0.2, height: size * 0.07)
                    .position(x: size * 0.5, y: size * (mouthY - 0.02))
            case .wink:
                dot(x: 0.34, y: eyeY)
                closedEye(x: 0.66, y: eyeY, bend: -1.4)
                smile(y: mouthY, width: 0.2, bend: 1.2)
            }
        }
        .frame(width: size, height: size)
    }

    private func dot(x: CGFloat, y: CGFloat) -> some View {
        Circle().fill(DSColor.avatarInk)
            .frame(width: size * 0.095, height: size * 0.095)
            .position(x: size * x, y: size * y)
    }

    private func closedEye(x: CGFloat, y: CGFloat, bend: CGFloat) -> some View {
        CurveShape(bend: bend)
            .stroke(DSColor.avatarInk, style: StrokeStyle(lineWidth: max(1.5, size * 0.035), lineCap: .round))
            .frame(width: size * 0.12, height: size * 0.06)
            .position(x: size * x, y: size * y)
    }

    private func smile(y: CGFloat, width: CGFloat, bend: CGFloat) -> some View {
        CurveShape(bend: bend)
            .stroke(DSColor.avatarInk, style: StrokeStyle(lineWidth: max(1.5, size * 0.04), lineCap: .round))
            .frame(width: size * width, height: size * 0.08)
            .position(x: size * 0.5, y: size * y)
    }

    // MARK: Accessory

    @ViewBuilder
    private var accessoryView: some View {
        switch look.accessory {
        case .none:
            EmptyView()
        case .leaf:
            LeafShape().fill(DSColor.leaf)
                .frame(width: size * 0.17, height: size * 0.26)
                .rotationEffect(.degrees(28), anchor: .bottom)
                .position(x: size * 0.56, y: size * 0.1)
        case .glasses:
            ZStack {
                Circle().stroke(DSColor.avatarInk, lineWidth: max(1.2, size * 0.028))
                    .frame(width: size * 0.2, height: size * 0.2)
                    .position(x: size * 0.34, y: size * (faceY - 0.06))
                Circle().stroke(DSColor.avatarInk, lineWidth: max(1.2, size * 0.028))
                    .frame(width: size * 0.2, height: size * 0.2)
                    .position(x: size * 0.66, y: size * (faceY - 0.06))
                Rectangle().fill(DSColor.avatarInk)
                    .frame(width: size * 0.12, height: max(1.2, size * 0.028))
                    .position(x: size * 0.5, y: size * (faceY - 0.06))
            }
        case .bow:
            ZStack {
                LeafShape().fill(DSColor.avatarPink)
                    .frame(width: size * 0.12, height: size * 0.2)
                    .rotationEffect(.degrees(-70), anchor: .bottom)
                    .position(x: size * 0.64, y: size * 0.16)
                LeafShape().fill(DSColor.avatarPink)
                    .frame(width: size * 0.12, height: size * 0.2)
                    .rotationEffect(.degrees(70), anchor: .bottom)
                    .position(x: size * 0.8, y: size * 0.16)
                Circle().fill(DSColor.avatarPink)
                    .frame(width: size * 0.09, height: size * 0.09)
                    .position(x: size * 0.72, y: size * 0.16)
            }
        case .star:
            StarShape().fill(DSColor.avatarGold)
                .overlay(StarShape().stroke(DSColor.avatarInk.opacity(0.5), lineWidth: max(0.8, size * 0.012)))
                .frame(width: size * 0.24, height: size * 0.24)
                .position(x: size * 0.76, y: size * 0.14)
        case .flower:
            ZStack {
                ForEach(0..<5, id: \.self) { index in
                    Circle().fill(DSColor.blossomWhite)
                        .frame(width: size * 0.09, height: size * 0.09)
                        .offset(y: -size * 0.07)
                        .rotationEffect(.degrees(Double(index) * 72))
                }
                Circle().fill(DSColor.blossomYellow).frame(width: size * 0.08, height: size * 0.08)
            }
            .position(x: size * 0.26, y: size * 0.16)
        }
    }
}
