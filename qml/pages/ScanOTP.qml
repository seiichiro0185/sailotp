/*
 * Copyright (c) 2014, Stefan Brand <seiichiro@seiichiro0185.org>
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without modification,
 * are permitted provided that the following conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright notice, this
 *    list of conditions and the following disclaimer.
 *
 * 2. Redistributions in binary form must reproduce the above copyright notice, this
 *    list of conditions and the following disclaimer in the documentation and/or other
 *    materials provided with the distribution.
 *
 * 3. The names of the contributors may not be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
 * AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
 * THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
 * FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 * (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
 * LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
 * THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
 * NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE,
 * EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

import QtQuick 2.0
import QtMultimedia 5.0
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import harbour.sailotp.QRScanner 1.0
import harbour.sailotp.FileIO 1.0
import "../lib/urldecoder.js" as URL
import "../lib/storage.js" as DB

Page {
  id: scanPage

  allowedOrientations: Orientation.All

  property QtObject parentPage: null
  property bool scanning: false
  property string pendingImage: ""
  // Google Authenticator import progress
  property string importTitle: ""
  property string importDetails: ""
  property var importedBatches: []
  property int importBatchId: -1
  property string hint: qsTr("Tap the picture to start / stop scanning. Pull down to add Token manually or to scan a picture.")

  Component.onDestruction: fileIO.remove(XDG_CACHE_DIR + "/qrscan.jpg")

  // Decode an image picked from the gallery once the picker page is gone
  onStatusChanged: {
    if (status === PageStatus.Active && pendingImage !== "") {
      var path = pendingImage;
      pendingImage = "";
      scanning = false;
      if (decoder.decodeImageFromFile(path) === "") {
        notify.show(qsTr("No QR-Code found in the picture."), 3000);
      }
    }
  }

  // Import all tokens from a Google Authenticator export code
  function importMigration(tag) {
    var res = URL.decodeMigration(tag);
    if (!res) {
      notify.show(qsTr("No valid Token data found."), 3000);
      return;
    }

    var added = 0, existing = 0;
    var sort = appWin.listModel.count;
    for (var i = 0; i < res.tokens.length; i++) {
      var t = res.tokens[i];
      if (DB.checkOTP(t.title, t.secret)) {
        existing++;
      } else {
        DB.addOTP(t.title, t.secret, t.type, t.type === "HOTP" ? t.counter : 0, sort + added, parseInt(t.digits), 0, parseInt(t.period));
        added++;
      }
    }
    if (added > 0) parentPage.refreshOTPList();

    var msg = qsTr("%1 new Token(s) added.").arg(added);
    if (existing > 0) msg += " " + qsTr("%1 already existed.").arg(existing);
    if (res.skipped.length > 0) msg += " " + qsTr("%1 skipped (unsupported algorithm).").arg(res.skipped.length);

    // Remember which codes of a multi-code export were scanned
    var batches = res.batchId === importBatchId ? importedBatches.slice() : [];
    importBatchId = res.batchId;
    if (batches.indexOf(res.batchIndex) < 0) batches.push(res.batchIndex);
    importedBatches = batches;

    var missing = [];
    for (var b = 0; b < res.batchSize; b++) {
      if (batches.indexOf(b) < 0) missing.push(b + 1);
    }

    if (missing.length === 0) {
      // Everything imported, back to the token list
      pageStack.pop();
      notify.show(qsTr("Import finished.") + " " + msg, 6000);
    } else {
      importTitle = qsTr("Code %1 of %2 imported").arg(res.batchIndex + 1).arg(res.batchSize);
      importDetails = msg + "\n\n" + qsTr("Still to scan: code %1.").arg(missing.join(", ")) + "\n"
          + qsTr("Show the next code on the other phone, then tap here to scan it.");
    }
  }

  Component {
    id: imagePickerPage
    ImagePickerPage {
      onSelectedContentPropertiesChanged: {
        scanPage.pendingImage = selectedContentProperties.filePath;
      }
    }
  }

  Timer {
    id: scanTimer
    interval: 100
    running: false
    repeat: false
    onTriggered: {
      if (fileIO.mkpath(XDG_CACHE_DIR)) {
        cam.imageCapture.captureToLocation(XDG_CACHE_DIR + "/qrscan.jpg");
      } else {
        notify.show(qsTr("Can't access temporary directory"), 3000);
      }
    }
  }

  SilicaFlickable {
    anchors.fill: parent

    PullDownMenu {
      MenuItem {
        text: qsTr("Add manually")
        onClicked: pageStack.replace(Qt.resolvedUrl("AddOTP.qml"), {parentPage: parentPage, paramNew: true})
      }
      MenuItem {
        text: qsTr("Scan from picture")
        onClicked: { scanning = false; pageStack.push(imagePickerPage) }
      }
    }

    PageHeader {
      id: header
      title: scanning ? qsTr("Scanning...") : (importTitle !== "" ? qsTr("Import") : qsTr("Scan Code"))
    }

    Camera {
      id: cam

      flash.mode: Camera.FlashOff
      captureMode: Camera.CaptureStillImage
      focus.focusMode: Camera.FocusContinuous
      imageCapture.onImageSaved: { decoder.decodeImageFromFile(path); }
    }

    QRScanner {
      id: decoder

      onTagFound: {
        scanning = false
        scanTimer.stop()
        // The picture may contain secrets, don't leave it in the cache
        fileIO.remove(XDG_CACHE_DIR + "/qrscan.jpg");
        if (URL.isMigration(tag)) {
          importMigration(tag);
          return;
        }
        var ret = URL.decode(tag);
        var len = 6
        var period = 30
        if (ret && ret.type !== "" && ret.title !== "" && ret.secret !== "" && (ret.counter !== "" || ret.type === "TOTP")) {
          if (ret.algorithm !== "SHA1") {
            notify.show(qsTr("Unsupported algorithm %1, only SHA1 is supported.").arg(ret.algorithm), 4000);
            return;
          }
          if (ret.digits !== "") {
            len = ret.digits
          }
          if (ret.period !== "" && parseInt(ret.period) > 0) {
            period = ret.period
          }
          pageStack.replace(Qt.resolvedUrl("AddOTP.qml"), {parentPage: parentPage, paramLabel: ret.title, paramKey: ret.secret.toUpperCase(), paramType: ret.type, paramCounter: ret.counter, paramLen: len, paramPeriod: period, paramNew: true})
        } else {
          notify.show(qsTr("No valid Token data found."), 3000);
        }
      }

      onDecodingFinished: {
        if (succeeded==false && scanning) {
          scanTimer.start();
        } else if (!scanning) {
          fileIO.remove(XDG_CACHE_DIR + "/qrscan.jpg");
        }
      }
    }

    FileIO {
      id: fileIO
    }

    VideoOutput {
      id: prev
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: header.bottom
      source: cam
      MouseArea {
        anchors.fill: parent
        onClicked: {
          if (scanning) {
            scanning = false;
          } else {
            scanning = true;
            scanTimer.start();
          }
        }
      }

      BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: scanning
      }

      // Result of the last Google Authenticator code, covers the preview
      // until the user taps to scan the next code
      Rectangle {
        anchors.fill: parent
        visible: importTitle !== "" && !scanning
        color: Theme.rgba(Theme.highlightDimmerColor, 0.9)

        Column {
          anchors.centerIn: parent
          width: parent.width - 2*Theme.paddingLarge
          spacing: Theme.paddingLarge

          Image {
            anchors.horizontalCenter: parent.horizontalCenter
            source: "image://theme/icon-l-acknowledge"
          }
          Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.highlightColor
            text: importTitle
          }
          Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeSmall
            text: importDetails
          }
        }
      }
    }

    Text {
      id: text

      anchors.top: prev.bottom
      anchors.topMargin: 32
      anchors.horizontalCenter: parent.horizontalCenter
      width: parent.width - 2*Theme.paddingLarge

      wrapMode: Text.Wrap
      maximumLineCount: 4
      font.pixelSize: Theme.fontSizeSmall
      color: Theme.primaryColor
      text: hint
    }
  }
}
