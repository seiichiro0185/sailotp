QT += core gui quick

INCLUDEPATH += $$PWD

HEADERS += $$PWD/qrscanner.h
SOURCES += $$PWD/qrscanner.cpp

# Use the system zxing-cpp library when it is available. It reads dense codes
# (e.g. Google Authenticator exports) photographed from a screen far more
# reliably than the bundled QZXing. Build with CONFIG+=no_system_zxing to
# use only the bundled decoder.
!no_system_zxing:packagesExist(zxing) {
    PKGCONFIG += zxing
    CONFIG += c++17
    DEFINES += HAVE_ZXING_CPP
}
