#include "qrscanner.h"

#include <QImage>
#include <QImageReader>
#include <QDebug>

#include "qzxing.h"

#ifdef HAVE_ZXING_CPP
#include <ZXing/ReadBarcode.h>

static QString readZXing(const QImage &source)
{
    // Convert here: Qt 5.6 returns RGB32 when smooth scaling a grayscale image
    QImage img = source.convertToFormat(QImage::Format_Grayscale8);

    ZXing::ReaderOptions options;
    options.setFormats(ZXing::BarcodeFormat::QRCode);
    options.setTryHarder(true);
    options.setTryRotate(true);

    ZXing::ImageView view(img.constBits(), img.width(), img.height(),
                          ZXing::ImageFormat::Lum, img.bytesPerLine());
    ZXing::Barcode result = ZXing::ReadBarcode(view, options);
    if (result.isValid())
        return QString::fromStdString(result.text());
    return QString();
}
#endif

QRScanner::QRScanner(QObject *parent) : QObject(parent)
{
}

QString QRScanner::decodeImageFromFile(const QString &path)
{
    QString text;

#ifdef HAVE_ZXING_CPP
    // Camera pictures can be 50 MP. Depending on how big the code is in the
    // picture, different resolutions work best, so try a few. Load the full
    // image and scale smoothly: the JPEG reader's own scaled loading loses
    // too much detail for dense codes.
    QImageReader reader(path);
    reader.setAutoTransform(true);
    QImage image = reader.read();
    if (image.isNull()) {
        qDebug() << "QRScanner: can't read" << path << reader.errorString();
    } else {
        const int sizes[] = { 4096, 3200, 2400, 1600, 1000 };
        bool triedOriginal = false;
        for (int size : sizes) {
            QImage scaled;
            if (qMax(image.width(), image.height()) <= size) {
                if (triedOriginal)
                    continue;
                triedOriginal = true;
                scaled = image;
            } else {
                scaled = image.scaled(size, size, Qt::KeepAspectRatio, Qt::SmoothTransformation);
            }
            text = readZXing(scaled);
            if (!text.isEmpty())
                break;
        }
    }
#else
    QZXing fallback;
    fallback.setDecoder(QZXing::DecoderFormat_QR_CODE);
    text = fallback.decodeImageFromFile(path);
#endif

    if (!text.isEmpty())
        emit tagFound(text);
    emit decodingFinished(!text.isEmpty());
    return text;
}
