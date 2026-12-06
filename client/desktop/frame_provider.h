#pragma once

#include <QImage>
#include <QQuickImageProvider>
#include <utility>

namespace grab {

class FrameProvider final : public QQuickImageProvider
{
public:
    explicit FrameProvider(QImage image)
        : QQuickImageProvider(QQuickImageProvider::Image), image_(std::move(image))
    {
    }

    QImage requestImage(const QString &, QSize *size, const QSize &) override
    {
        if (size) {
            *size = image_.size();
        }
        return image_;
    }

private:
    QImage image_;
};

}
