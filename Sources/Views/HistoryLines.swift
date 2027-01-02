import SwiftUI

struct HistoryTrace {
    let color: Color
    let points: [HistoryPoint]
}

struct HistoryScale {
    let start: Date
    let duration: Double
    let lower: Double
    let upper: Double

    func position(_ point: HistoryPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: point.date.timeIntervalSince(start) / duration * size.width,
            y: (upper - point.value) / (upper - lower) * size.height)
    }
}

/// Векторные слои хранят контуры до изменения данных или размера окна.
/// Положение курсора обновляется независимо от них.
struct HistoryLines: NSViewRepresentable {
    let traces: [HistoryTrace]
    let scale: HistoryScale
    var fill = false

    func makeNSView(context: Context) -> PlotView { PlotView() }

    func updateNSView(_ view: PlotView, context: Context) {
        view.plot = self
        view.needsLayout = true
    }

    final class PlotView: NSView {
        var plot: HistoryLines?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            guard let plot, !bounds.isEmpty else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.sublayers = plot.layers(in: bounds)
            }
        }
    }

    private func layers(in rect: CGRect) -> [CALayer] {
        var layers = [CALayer]()
        let area = CGMutablePath()
        let dots = CGMutablePath()
        let contour = CGMutablePath()
        for trace in traces {
            let positions = trace.points.map { scale.position($0, in: rect.size) }
            guard let first = positions.first, let last = positions.last else { continue }
            let color = NSColor(trace.color).cgColor
            if positions.count == 1 {
                let dot = CGRect(x: first.x - 3, y: first.y - 3, width: 6, height: 6)
                if fill {
                    dots.addEllipse(in: dot)
                } else {
                    layers.append(shape(CGPath(ellipseIn: dot, transform: nil), rect, color))
                }
                continue
            }
            let path = CGMutablePath()
            path.addLines(between: positions)
            if fill {
                contour.addPath(path)
                area.addPath(path)
                area.addLine(to: CGPoint(x: last.x, y: rect.height))
                area.addLine(to: CGPoint(x: first.x, y: rect.height))
                area.closeSubpath()
            } else {
                layers.append(line(path, rect, color))
            }
        }
        if fill, let first = traces.first {
            let color = NSColor(first.color)
            let gradient = CAGradientLayer()
            gradient.frame = rect
            gradient.colors = [
                color.withAlphaComponent(0.23).cgColor, color.withAlphaComponent(0.015).cgColor,
            ]
            gradient.mask = shape(area, rect, NSColor.black.cgColor)
            layers.append(gradient)
            layers.append(line(contour, rect, color.cgColor))
            if !dots.isEmpty { layers.append(shape(dots, rect, color.cgColor)) }
        }
        return layers
    }

    private func line(_ path: CGPath, _ rect: CGRect, _ color: CGColor) -> CAShapeLayer {
        let line = shape(path, rect, nil)
        line.lineWidth = 2
        line.lineJoin = .round
        line.lineCap = .round
        line.strokeColor = color
        return line
    }

    private func shape(_ path: CGPath, _ rect: CGRect, _ fill: CGColor?) -> CAShapeLayer {
        let shape = CAShapeLayer()
        shape.frame = rect
        shape.path = path
        shape.fillColor = fill
        return shape
    }
}
