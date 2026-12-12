import AppKit
import SwiftUI

/// 悬停反馈: 鼠标移上去时垫一层很淡的底色, 需要时把指针换成手型。
///
/// 背景用「加 padding → 画底色 → 减同样的 padding」外扩出去, 布局占位复原,
/// 所以给行加反馈不会把左栏原本对齐的文字整体推歪, 相邻两行之间也不会多出空隙。
///
/// 指针必须成对 push/pop: 这里只在悬停状态真正翻转时才动光标栈,
/// 快速划动漏掉一次事件也不会把指针永久卡在手型上。
struct HoverHighlight: ViewModifier {
    var cornerRadius: CGFloat = 5
    var horizontalOutset: CGFloat = 6
    var verticalOutset: CGFloat = 2
    var pointer: Bool = false
    var opacity: Double = 0.075

    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, horizontalOutset)
            .padding(.vertical, verticalOutset)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.secondary.opacity(isHovering ? opacity : 0))
            )
            .padding(.horizontal, -horizontalOutset)
            .padding(.vertical, -verticalOutset)
            .contentShape(Rectangle())
            .onHover { inside in
                if pointer {
                    PointerCursor.set(inside)
                }
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovering = inside
                }
            }
            .onDisappear {
                // 行被整体销毁(切页/换日期)时不会再收到 onHover(false), 这里兜底收针。
                if pointer {
                    PointerCursor.set(false)
                }
            }
    }
}

/// 只改指针, 不给底色。用在图标按钮这种自己已经有高亮的地方。
struct PointerOnHover: ViewModifier {
    func body(content: Content) -> some View {
        content.onHover { inside in
            PointerCursor.set(inside)
        }
    }
}

/// 光标栈的薄封装。多次 push 不 pop 会让指针一直保持手型,
/// 因此这里用引用计数式的 push/pop 配对, 并由调用方保证状态翻转才调用。
enum PointerCursor {
    private static var depth = 0

    static func set(_ hovering: Bool) {
        if hovering {
            depth += 1
            NSCursor.pointingHand.push()
        } else if depth > 0 {
            depth -= 1
            NSCursor.pop()
        }
    }
}

extension View {
    func hoverHighlight(cornerRadius: CGFloat = 5,
                        horizontalOutset: CGFloat = 6,
                        verticalOutset: CGFloat = 2,
                        pointer: Bool = false,
                        opacity: Double = 0.075) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius,
                                horizontalOutset: horizontalOutset,
                                verticalOutset: verticalOutset,
                                pointer: pointer,
                                opacity: opacity))
    }

    func pointerOnHover() -> some View {
        modifier(PointerOnHover())
    }
}
