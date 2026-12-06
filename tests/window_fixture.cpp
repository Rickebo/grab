#include <QGuiApplication>
#include <QImage>
#include <QPainter>
#include <QRasterWindow>

class ColorWindow : public QRasterWindow
{
public:
    explicit ColorWindow(const QColor &color) : color_(color) {}

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter painter(this);
        painter.fillRect(QRect(QPoint(), size()), color_);
    }

private:
    QColor color_;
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
    if (args.size() != 3) {
        return 2;
    }
    app.setApplicationDisplayName(args.at(1));
    ColorWindow window(QColor(args.at(2)));
    window.setTitle(args.at(1));
    window.showMaximized();
    return app.exec();
}
