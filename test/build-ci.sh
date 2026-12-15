#!/bin/sh
set -e

# Builds clientVBML and Sky-runtime in build/ci on Windows, and puts them in build/ci/bin and
# build/ci/sky. It takes a while the first time, because it downloads Qt and the other
# dependencies.

#--------------------------------------------------------------------------------------------------
# Settings
#--------------------------------------------------------------------------------------------------

root=$(dirname "$(dirname "$(readlink -f "$0")")")

platform="win64"

#--------------------------------------------------------------------------------------------------
# Build
#--------------------------------------------------------------------------------------------------

mkdir -p "$root/build/ci"

cd "$root/build/ci"

if [ ! -d clientVBML ]; then

    git clone --depth 1 https://github.com/omega-gg/clientVBML
else
    git -C clientVBML pull

    git -C Sky pull
fi

cd clientVBML

# NOTE: This clones Sky and 3rdparty next to clientVBML.
sh 3rdparty.sh $platform all

cd ../Sky

sh configure.sh $platform

sh build.sh $platform tools

cd ../clientVBML

sh configure.sh $platform

# NOTE: We don't want 'all' or 'deploy' here, a deploy build gets its backends from GitHub.
sh build.sh $platform

#--------------------------------------------------------------------------------------------------
# Deploy
#--------------------------------------------------------------------------------------------------

# NOTE: This way the folder works on its own and can be cached.
Qt=$(ls -d ../3rdparty/$platform/Qt/*/ | tail -1)

bin=../bin

mkdir -p $bin/tls $bin/platforms $bin/QtQuick $bin/QtQml

# NOTE: bin holds the webview folder of WLoaderWeb.
cp -r bin/* $bin 2> /dev/null || true

cp "$Qt"bin/Qt6Core.dll            $bin
cp "$Qt"bin/Qt6Core5Compat.dll     $bin
cp "$Qt"bin/Qt6Network.dll         $bin
cp "$Qt"bin/Qt6Qml.dll             $bin
cp "$Qt"bin/Qt6Xml.dll             $bin
cp "$Qt"bin/Qt6Gui.dll             $bin
cp "$Qt"bin/Qt6OpenGL.dll          $bin
cp "$Qt"bin/Qt6Quick.dll           $bin
cp "$Qt"bin/Qt6Widgets.dll         $bin
cp "$Qt"bin/Qt6QmlMeta.dll         $bin
cp "$Qt"bin/Qt6QmlModels.dll       $bin
cp "$Qt"bin/Qt6QmlWorkerScript.dll $bin
cp "$Qt"bin/Qt6WebView*.dll        $bin

cp "$Qt"plugins/tls/qopensslbackend.dll  $bin/tls
cp "$Qt"plugins/tls/qschannelbackend.dll $bin/tls

cp "$Qt"plugins/platforms/qwindows.dll $bin/platforms

cp "$Qt"qml/QtQuick/qtquick2plugin.dll "$Qt"qml/QtQuick/qmldir $bin/QtQuick

cp -r "$Qt"qml/QtQml/WorkerScript $bin/QtQml
cp -r "$Qt"qml/QtWebView          $bin

#--------------------------------------------------------------------------------------------------
# Sky-runtime
#--------------------------------------------------------------------------------------------------

cd "$root/build/ci"

if [ ! -d Sky-runtime ]; then

    git clone --depth 1 https://github.com/omega-gg/Sky-runtime
else
    git -C Sky-runtime pull
fi

cd Sky-runtime

# NOTE: This switches Sky from VLC to FFmpeg, so it comes after clientVBML.
sh 3rdparty.sh $platform all

cd ../Sky

sh configure.sh $platform

# NOTE: This also gathers Qt and the other libraries in Sky/deploy.
sh build.sh $platform tools

cd ../Sky-runtime

sh configure.sh $platform

sh build.sh $platform

sky=../sky

rm -rf $sky

mkdir $sky

cp -r ../Sky/deploy/. bin/. $sky

# NOTE: The player needs neither the git of the runtime nor its storage.
rm -rf $sky/git $sky/storage
