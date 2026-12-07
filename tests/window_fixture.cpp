#include <QGuiApplication>
#include <QImage>
#include <QPainter>
#include <QRasterWindow>

class ColorWindow : public QRasterWindow
{
public:
    ColorWindow(const QColor &color, bool pattern) : color_(color), pattern_(pattern) {}

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter painter(this);
        painter.fillRect(QRect(QPoint(), size()), color_);
        if (pattern_) {
            painter.fillRect(QRect(width() / 2 - 60, height() / 2 - 110, 30, 190), QColor("#164b6c"));
            painter.fillRect(QRect(width() / 2 + 25, height() / 2 + 9, 170, 37), QColor("#e9b23a"));
        }
    }

private:
    QColor color_;
    bool pattern_;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    const auto args = app.arguments();
    if (args.size() == 4 && args.at(1) == QStringLiteral("--check-color")) {
        const QImage image(args.at(2));
        if (image.isNull()) {
            return 1;
        }
        return image.pixelColor(image.width() / 2, image.height() / 2) == QColor(args.at(3)) ? 0 : 1;
    }
    const bool pattern = args.size() == 4 && args.at(3) == QStringLiteral("--pattern");
    if (args.size() != 3 && !pattern) {
        return 2;
    }
    app.setApplicationDisplayName(args.at(1));
    ColorWindow window(QColor(args.at(2)), pattern);
    window.setTitle(args.at(1));
    window.showMaximized();
    return app.exec();
}
