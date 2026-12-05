#include "capture.h"

#include <QPainter>
#include <QtTest>

class CaptureGeometryTest : public QObject
{
    Q_OBJECT

private slots:
    void preservesPortalPixelsWithMixedDisplayScaling()
    {
        const QRect workspace(0, 0, 1728, 432);
        const QRect left(0, 0, 640, 360);
        const QRect right(960, 0, 768, 432);
        QImage portalFrame(2592, 648, QImage::Format_RGB32);
        portalFrame.fill(Qt::black);
        {
            QPainter painter(&portalFrame);
            painter.fillRect(QRect(0, 0, 960, 540), Qt::red);
            painter.fillRect(QRect(1440, 0, 1152, 648), Qt::blue);
        }

        const QImage leftFrame = grab::frameForDisplay(portalFrame, workspace, left);
        QCOMPARE(leftFrame.size(), QSize(960, 540));
        QCOMPARE(leftFrame.pixelColor(959, 539), QColor(Qt::red));
        const QImage rightFrame = grab::frameForDisplay(portalFrame, workspace, right);
        QCOMPARE(rightFrame.size(), QSize(1152, 648));
        QCOMPARE(rightFrame.pixelColor(0, 0), QColor(Qt::blue));
    }

    void keepsSingleDisplayFrame()
    {
        QImage portalFrame(960, 540, QImage::Format_RGB32);
        portalFrame.fill(Qt::green);
        QCOMPARE(grab::frameForDisplay(portalFrame, QRect(0, 0, 1728, 432), QRect(0, 0, 640, 360)),
                 portalFrame);
    }
};

QTEST_APPLESS_MAIN(CaptureGeometryTest)
#include "capture_test.moc"
