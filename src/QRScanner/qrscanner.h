#ifndef QRSCANNER_H
#define QRSCANNER_H

#include <QObject>
#include <QString>

// Reads a QR-Code from an image file. Uses zxing-cpp when available
// (several image sizes are tried), otherwise the bundled QZXing.
class QRScanner : public QObject
{
    Q_OBJECT
public:
    explicit QRScanner(QObject *parent = 0);

    // Returns the decoded text, or an empty string if no code was found.
    // Also emits tagFound() on success and decodingFinished() in any case.
    Q_INVOKABLE QString decodeImageFromFile(const QString &path);

signals:
    void tagFound(const QString &tag);
    void decodingFinished(bool succeeded);
};

#endif // QRSCANNER_H
