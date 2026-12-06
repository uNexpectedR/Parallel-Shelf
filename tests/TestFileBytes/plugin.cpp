#include "filebytes.h"
#include "path_guard.h"

#include <QDir>
#include <QFileInfo>
#include <QQmlEngine>
#include <QQmlExtensionPlugin>
#include <QQuickImageProvider>

#if defined(Q_OS_UNIX)
#include <dlfcn.h>
#endif

static void configureTestViewDir()
{
#if defined(Q_OS_UNIX)
    static volatile int anchor = 1;
    Dl_info info;
    info.dli_fname = nullptr;
    if (dladdr(const_cast<int *>(&anchor), &info) && info.dli_fname && info.dli_fname[0]) {
        QDir dir = QFileInfo(QString::fromLocal8Bit(info.dli_fname)).absoluteDir();
        for (int i = 0; i < 6; ++i) {
            const QString qml = dir.filePath(QStringLiteral("src/qml"));
            if (QFileInfo(qml + QStringLiteral("/Main.qml")).isFile()
                    && QFileInfo(qml + QStringLiteral("/PdfPages.qml")).isFile()) {
                parallelShelfSetViewDirForTest(QFileInfo(qml).canonicalFilePath());
                return;
            }
            if (!dir.cdUp())
                break;
        }
    }
#endif
}

class SandboxMediaImageProvider : public QQuickImageProvider
{
public:
    SandboxMediaImageProvider()
        : QQuickImageProvider(QQuickImageProvider::Image)
    {
    }

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override
    {
        QImage img = FileBytes::sandboxImageLookup(id);
        if (size)
            *size = img.size();
        if (!img.isNull() && requestedSize.width() > 0 && requestedSize.height() > 0)
            img = img.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        return img;
    }
};

// qmltestrunner only. Not packed in the lgx. Basecamp 0.3.2 QmlSandbox
// rejects a view qmldir that contains `plugin`.
class FileBytesPlugin : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override
    {
        configureTestViewDir();
        qmlRegisterSingletonType<FileBytes>(uri, 1, 0, "TestFileBytes",
            [](QQmlEngine *, QJSEngine *) -> QObject * {
                return new FileBytes;
            });
    }

    void initializeEngine(QQmlEngine *engine, const char *uri) override
    {
        Q_UNUSED(uri);
        if (engine)
            engine->addImageProvider(QStringLiteral("sandbox-media"),
                                     new SandboxMediaImageProvider());
    }
};

#include "plugin.moc"
