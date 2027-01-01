#include "engine/platform/AndroidUri.h"

#include <QFileInfo>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#include <QMimeDatabase>
#include <QtCore/qcoreapplication_platform.h>

#include <atomic>
#include <cerrno>
#include <sys/sendfile.h>
#include <unistd.h>
#endif

namespace {

std::unique_ptr<QFile> openTarget(const QString &target, QIODevice::OpenMode mode)
{
    if (target.isEmpty())
        return {};

    auto file = std::make_unique<QFile>(target);
    if (!file->open(mode))
        return {};
    return file;
}

#ifdef Q_OS_ANDROID
QJniObject contentResolver()
{
    QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid())
        return {};
    return context.callObjectMethod("getContentResolver", "()Landroid/content/ContentResolver;");
}

QJniObject javaUri(const QUrl &url)
{
    return QJniObject::callStaticObjectMethod(
        "android/net/Uri", "parse", "(Ljava/lang/String;)Landroid/net/Uri;",
        QJniObject::fromString(url.toString(QUrl::FullyEncoded)).object<jstring>());
}

// Qt's content file engine re-encodes the document id, so "test(1).mp3" becomes "test%281%29.mp3"
// and the provider rejects it. Opening the descriptor here keeps the URI string exactly as granted.
std::unique_ptr<QFile> openContentUri(const QUrl &url, QIODevice::OpenMode mode)
{
    QJniObject resolver = contentResolver();
    QJniObject uri = javaUri(url);
    if (!resolver.isValid() || !uri.isValid())
        return {};

    QJniEnvironment env;
    auto openFd = [&](const QString &fdMode) {
        QJniObject pfd = resolver.callObjectMethod(
            "openFileDescriptor",
            "(Landroid/net/Uri;Ljava/lang/String;)Landroid/os/ParcelFileDescriptor;",
            uri.object(), QJniObject::fromString(fdMode).object<jstring>());
        if (env.checkAndClearExceptions())
            return QJniObject();
        return pfd;
    };
    const bool write = mode & QIODevice::WriteOnly;
    // "wt" truncates; some providers only accept "w".
    QJniObject pfd = openFd(write ? QStringLiteral("wt") : QStringLiteral("r"));
    if (!pfd.isValid() && write)
        pfd = openFd(QStringLiteral("w"));
    if (!pfd.isValid())
        return {};

    const int fd = pfd.callMethod<jint>("detachFd", "()I");
    if (env.checkAndClearExceptions() || fd < 0)
        return {};
    auto file = std::make_unique<QFile>();
    if (!file->open(fd, mode, QFileDevice::AutoCloseHandle)) {
        ::close(fd);
        return {};
    }
    return file;
}

std::atomic<int> g_keepScreenOnHolders{0};

// The flag has to be set on the activity's window from the Android UI thread; setting it from the
// Qt thread silently does nothing.
void setKeepScreenOnFlag(bool on)
{
    QNativeInterface::QAndroidApplication::runOnAndroidMainThread([on] {
        QJniObject activity = QNativeInterface::QAndroidApplication::context();
        if (!activity.isValid())
            return;
        QJniObject window = activity.callObjectMethod("getWindow", "()Landroid/view/Window;");
        if (!window.isValid())
            return;
        // WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        constexpr jint kFlagKeepScreenOn = 0x00000080;
        if (on)
            window.callMethod<void>("addFlags", "(I)V", kFlagKeepScreenOn);
        else
            window.callMethod<void>("clearFlags", "(I)V", kFlagKeepScreenOn);
    });
}
#endif

} // namespace

bool AndroidUri::isContentUri(const QUrl &url)
{
    return url.scheme().compare(QLatin1String("content"), Qt::CaseInsensitive) == 0;
}

QString AndroidUri::filePath(const QUrl &url)
{
    if (url.isLocalFile())
        return url.toLocalFile();
    if (isContentUri(url))
        return url.toString(QUrl::FullyEncoded);
    return {};
}

QString AndroidUri::localPath(const QUrl &url)
{
    return url.isLocalFile() ? url.toLocalFile() : QString();
}

std::unique_ptr<QFile> AndroidUri::openForRead(const QUrl &url)
{
#ifdef Q_OS_ANDROID
    if (isContentUri(url))
        return openContentUri(url, QIODevice::ReadOnly);
#endif
    return openTarget(filePath(url), QIODevice::ReadOnly);
}

std::unique_ptr<QFile> AndroidUri::openForWrite(const QUrl &url)
{
#ifdef Q_OS_ANDROID
    if (isContentUri(url))
        return openContentUri(url, QIODevice::WriteOnly | QIODevice::Truncate);
#endif
    return openTarget(filePath(url), QIODevice::WriteOnly | QIODevice::Truncate);
}

QString AndroidUri::displayName(const QUrl &url)
{
#ifdef Q_OS_ANDROID
    if (isContentUri(url)) {
        QJniObject resolver = contentResolver();
        QJniObject uri = javaUri(url);
        if (!resolver.isValid() || !uri.isValid())
            return url.fileName();

        QJniEnvironment env;
        jobjectArray noStrings = nullptr;
        jstring noString = nullptr;
        QJniObject cursor = resolver.callObjectMethod(
            "query",
            "(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;"
            "Ljava/lang/String;)Landroid/database/Cursor;",
            uri.object(), noStrings, noString, noStrings, noString);
        env.checkAndClearExceptions();

        QString name;
        if (cursor.isValid()) {
            if (cursor.callMethod<jboolean>("moveToFirst", "()Z")) {
                // OpenableColumns.DISPLAY_NAME
                const jint column = cursor.callMethod<jint>(
                    "getColumnIndex", "(Ljava/lang/String;)I",
                    QJniObject::fromString(QStringLiteral("_display_name")).object<jstring>());
                if (column >= 0) {
                    name = cursor.callObjectMethod("getString", "(I)Ljava/lang/String;", column)
                               .toString();
                }
            }
            cursor.callMethod<void>("close", "()V");
            env.checkAndClearExceptions();
        }

        if (name.isEmpty())
            name = url.fileName();
        if (!QFileInfo(name).suffix().isEmpty())
            return name;

        const QJniObject type = resolver.callObjectMethod(
            "getType", "(Landroid/net/Uri;)Ljava/lang/String;", uri.object());
        env.checkAndClearExceptions();
        const QString suffix = QMimeDatabase().mimeTypeForName(type.toString()).preferredSuffix();
        return suffix.isEmpty() ? name : name + QLatin1Char('.') + suffix;
    }
#endif
    return url.isLocalFile() ? QFileInfo(url.toLocalFile()).fileName() : url.fileName();
}

bool AndroidUri::takePersistableReadPermission(const QUrl &url)
{
#ifdef Q_OS_ANDROID
    if (!isContentUri(url))
        return false;

    QJniObject resolver = contentResolver();
    QJniObject uri = javaUri(url);
    if (!resolver.isValid() || !uri.isValid())
        return false;

    constexpr jint kFlagGrantRead = 0x00000001; // Intent.FLAG_GRANT_READ_URI_PERMISSION
    resolver.callMethod<void>("takePersistableUriPermission", "(Landroid/net/Uri;I)V", uri.object(),
                              kFlagGrantRead);
    // SecurityException when the picker handed out a grant that was never persistable. There is
    // nothing to undo and nothing to report: the URI still reads until the process ends.
    QJniEnvironment env;
    return !env.checkAndClearExceptions();
#else
    Q_UNUSED(url);
    return false;
#endif
}

bool AndroidUri::takePersistableReadWritePermission(const QUrl &url)
{
#ifdef Q_OS_ANDROID
    if (!isContentUri(url))
        return false;

    QJniObject resolver = contentResolver();
    QJniObject uri = javaUri(url);
    if (!resolver.isValid() || !uri.isValid())
        return false;

    constexpr jint kFlagGrantRead = 0x00000001;  // Intent.FLAG_GRANT_READ_URI_PERMISSION
    constexpr jint kFlagGrantWrite = 0x00000002; // Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    resolver.callMethod<void>("takePersistableUriPermission", "(Landroid/net/Uri;I)V", uri.object(),
                              kFlagGrantRead | kFlagGrantWrite);
    QJniEnvironment env;
    if (!env.checkAndClearExceptions())
        return true;

    // A call that throws takes nothing at all, not the half it could honour, so asking for both on
    // an ACTION_OPEN_DOCUMENT result (read-only by nature) would lose the read grant too. Re-take
    // read alone; the document stays openable, it just cannot be saved in place.
    return takePersistableReadPermission(url);
#else
    Q_UNUSED(url);
    return false;
#endif
}

bool AndroidUri::deleteDocument(const QUrl &url)
{
#ifdef Q_OS_ANDROID
    if (!isContentUri(url))
        return false;

    QJniObject resolver = contentResolver();
    QJniObject uri = javaUri(url);
    if (!resolver.isValid() || !uri.isValid())
        return false;

    QJniEnvironment env;
    const jboolean deleted = QJniObject::callStaticMethod<jboolean>(
        "android/provider/DocumentsContract", "deleteDocument",
        "(Landroid/content/ContentResolver;Landroid/net/Uri;)Z", resolver.object(), uri.object());
    // FileNotFoundException for a document that is already gone, SecurityException for a provider
    // that never granted delete. Either way the truncate below is what is left to try.
    if (deleted && !env.checkAndClearExceptions())
        return true;
    env.checkAndClearExceptions();

    // Providers are free to refuse deletion (no FLAG_SUPPORTS_DELETE). Opening for write truncates,
    // so what stays behind is an empty file rather than a half-written one that reads as a playable
    // video and plays as garbage.
    return openForWrite(url) != nullptr;
#else
    Q_UNUSED(url);
    return false;
#endif
}

#ifdef Q_OS_ANDROID
namespace {

bool isReadableLocalFile(const QString &path)
{
    if (path.isEmpty() || !path.startsWith(QLatin1Char('/')))
        return false;
    const QFileInfo info(path);
    if (!info.exists() || !info.isFile())
        return false;
    return ::access(path.toUtf8().constData(), R_OK) == 0;
}

QString queryStringColumn(const QJniObject &resolver, const QJniObject &uri,
                          const QString &columnName,
                          const QString &selection = {},
                          const QStringList &selectionArgs = {})
{
    if (!resolver.isValid() || !uri.isValid())
        return {};
    QJniEnvironment env;
    jclass stringClass = env->FindClass("java/lang/String");
    if (!stringClass) {
        env.checkAndClearExceptions();
        return {};
    }

    jobjectArray projection = env->NewObjectArray(1, stringClass, nullptr);
    env->SetObjectArrayElement(projection, 0, QJniObject::fromString(columnName).object<jstring>());

    jobjectArray argsArray = nullptr;
    if (!selectionArgs.isEmpty()) {
        argsArray = env->NewObjectArray(selectionArgs.size(), stringClass, nullptr);
        for (int i = 0; i < selectionArgs.size(); ++i) {
            env->SetObjectArrayElement(
                argsArray, i, QJniObject::fromString(selectionArgs.at(i)).object<jstring>());
        }
    }

    jstring selJ = selection.isEmpty() ? nullptr : QJniObject::fromString(selection).object<jstring>();
    QJniObject cursor = resolver.callObjectMethod(
        "query",
        "(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;"
        "Ljava/lang/String;)Landroid/database/Cursor;",
        uri.object(), projection, selJ, argsArray, static_cast<jstring>(nullptr));
    env.checkAndClearExceptions();

    QString out;
    if (cursor.isValid()) {
        if (cursor.callMethod<jboolean>("moveToFirst", "()Z")) {
            const jint col = cursor.callMethod<jint>(
                "getColumnIndex", "(Ljava/lang/String;)I",
                QJniObject::fromString(columnName).object<jstring>());
            if (col >= 0) {
                const QJniObject val =
                    cursor.callObjectMethod("getString", "(I)Ljava/lang/String;", col);
                if (val.isValid())
                    out = val.toString();
            }
        }
        cursor.callMethod<void>("close", "()V");
        env.checkAndClearExceptions();
    }

    if (argsArray)
        env->DeleteLocalRef(argsArray);
    env->DeleteLocalRef(projection);
    env->DeleteLocalRef(stringClass);
    return out;
}

qint64 queryLongColumn(const QJniObject &resolver, const QJniObject &uri,
                       const QString &columnName)
{
    if (!resolver.isValid() || !uri.isValid())
        return -1;
    QJniEnvironment env;
    jclass stringClass = env->FindClass("java/lang/String");
    if (!stringClass) {
        env.checkAndClearExceptions();
        return -1;
    }

    jobjectArray projection = env->NewObjectArray(1, stringClass, nullptr);
    env->SetObjectArrayElement(projection, 0, QJniObject::fromString(columnName).object<jstring>());

    QJniObject cursor = resolver.callObjectMethod(
        "query",
        "(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;"
        "Ljava/lang/String;)Landroid/database/Cursor;",
        uri.object(), projection, static_cast<jstring>(nullptr),
        static_cast<jobjectArray>(nullptr), static_cast<jstring>(nullptr));
    env.checkAndClearExceptions();

    qint64 out = -1;
    if (cursor.isValid()) {
        if (cursor.callMethod<jboolean>("moveToFirst", "()Z")) {
            const jint col = cursor.callMethod<jint>(
                "getColumnIndex", "(Ljava/lang/String;)I",
                QJniObject::fromString(columnName).object<jstring>());
            if (col >= 0)
                out = cursor.callMethod<jlong>("getLong", "(I)J", col);
        }
        cursor.callMethod<void>("close", "()V");
        env.checkAndClearExceptions();
    }

    env->DeleteLocalRef(projection);
    env->DeleteLocalRef(stringClass);
    return out;
}

QString queryMediaStorePath(const QJniObject &resolver, const QString &storeUriString,
                            const QString &selection, const QStringList &args)
{
    QJniObject storeUri = QJniObject::callStaticObjectMethod(
        "android/net/Uri", "parse", "(Ljava/lang/String;)Landroid/net/Uri;",
        QJniObject::fromString(storeUriString).object<jstring>());
    QJniEnvironment env;
    if (env.checkAndClearExceptions() || !storeUri.isValid())
        return {};

    const QString dataPath =
        queryStringColumn(resolver, storeUri, QStringLiteral("_data"), selection, args);
    if (isReadableLocalFile(dataPath))
        return dataPath;

    const QString relPath =
        queryStringColumn(resolver, storeUri, QStringLiteral("relative_path"), selection, args);
    const QString dispName =
        queryStringColumn(resolver, storeUri, QStringLiteral("_display_name"), selection, args);
    if (!relPath.isEmpty() && !dispName.isEmpty()) {
        const QString built = QStringLiteral("/storage/emulated/0/") + relPath + dispName;
        if (isReadableLocalFile(built))
            return built;
    }
    return {};
}

} // namespace
#endif

QString AndroidUri::resolveReadableLocalPath(const QUrl &url)
{
    if (url.isLocalFile()) {
        const QString p = url.toLocalFile();
#ifdef Q_OS_ANDROID
        return isReadableLocalFile(p) ? p : QString();
#else
        return p;
#endif
    }
#ifdef Q_OS_ANDROID
    if (!isContentUri(url))
        return {};

    QJniObject resolver = contentResolver();
    QJniObject uri = javaUri(url);
    if (!resolver.isValid() || !uri.isValid())
        return {};

    QJniEnvironment env;
    // 1. Direct _data lookup (works on many MediaStore & Gallery URIs).
    const QString directData = queryStringColumn(resolver, uri, QStringLiteral("_data"));
    if (isReadableLocalFile(directData))
        return directData;

    const QString authority =
        uri.callObjectMethod("getAuthority", "()Ljava/lang/String;").toString();
    env.checkAndClearExceptions();

    const QString docId = QJniObject::callStaticObjectMethod(
        "android/provider/DocumentsContract", "getDocumentId",
        "(Landroid/net/Uri;)Ljava/lang/String;", uri.object()).toString();
    env.checkAndClearExceptions();

    // 2. External storage documents ("primary:DCIM/Camera/dji_mimo_...mp4").
    if (authority == QLatin1String("com.android.externalstorage.documents") && !docId.isEmpty()) {
        const int colon = docId.indexOf(QLatin1Char(':'));
        if (colon > 0) {
            const QString vol = docId.left(colon);
            const QString rel = docId.mid(colon + 1);
            QString candidate;
            if (vol.compare(QLatin1String("primary"), Qt::CaseInsensitive) == 0)
                candidate = QStringLiteral("/storage/emulated/0/") + rel;
            else if (vol.compare(QLatin1String("home"), Qt::CaseInsensitive) == 0)
                candidate = QStringLiteral("/storage/emulated/0/Documents/") + rel;
            else
                candidate = QStringLiteral("/storage/") + vol + QLatin1Char('/') + rel;
            if (isReadableLocalFile(candidate))
                return candidate;
        }
    }

    // 3. Downloads documents ("raw:/storage/...").
    if (authority == QLatin1String("com.android.providers.downloads.documents")
        && docId.startsWith(QLatin1String("raw:"))) {
        const QString rawPath = docId.mid(4);
        if (isReadableLocalFile(rawPath))
            return rawPath;
    }

    // 4. Media documents ("video:12345", "image:12345", "audio:12345").
    if (authority == QLatin1String("com.android.providers.media.documents") && !docId.isEmpty()) {
        const int colon = docId.indexOf(QLatin1Char(':'));
        if (colon > 0) {
            const QString kind = docId.left(colon);
            const QString id = docId.mid(colon + 1);
            QString store;
            if (kind == QLatin1String("video"))
                store = QStringLiteral("content://media/external/video/media");
            else if (kind == QLatin1String("image"))
                store = QStringLiteral("content://media/external/images/media");
            else if (kind == QLatin1String("audio"))
                store = QStringLiteral("content://media/external/audio/media");
            if (!store.isEmpty()) {
                const QString p = queryMediaStorePath(
                    resolver, store, QStringLiteral("_id=?"), {id});
                if (!p.isEmpty())
                    return p;
            }
        }
    }

    // 5. Android 13–17 Photo Picker URIs ("content://media/picker/.../media/<id>").
    const QString path = uri.callObjectMethod("getPath", "()Ljava/lang/String;").toString();
    env.checkAndClearExceptions();
    const QString mediaMarker = QStringLiteral("/media/");
    const int markerIdx = path.lastIndexOf(mediaMarker);
    if (markerIdx >= 0) {
        const QString tailId = path.mid(markerIdx + mediaMarker.size());
        bool ok = false;
        tailId.toLongLong(&ok);
        if (ok) {
            const QStringList stores = {
                QStringLiteral("content://media/external/video/media"),
                QStringLiteral("content://media/external/images/media"),
                QStringLiteral("content://media/external/audio/media")
            };
            for (const QString &store : stores) {
                const QString p = queryMediaStorePath(
                    resolver, store, QStringLiteral("_id=?"), {tailId});
                if (!p.isEmpty())
                    return p;
            }
        }
    }

    // 6. Exact (display_name + byte size) fallback in MediaStore — handles Android 13–17
    // Photo Picker / HyperOS URIs whose picker ID differs from the underlying MediaStore _id.
    const QString dispName =
        queryStringColumn(resolver, uri, QStringLiteral("_display_name"));
    const qint64 byteSize = queryLongColumn(resolver, uri, QStringLiteral("_size"));
    if (!dispName.isEmpty() && byteSize > 0) {
        const QStringList stores = {
            QStringLiteral("content://media/external/video/media"),
            QStringLiteral("content://media/external/images/media"),
            QStringLiteral("content://media/external/audio/media")
        };
        const QString sizeStr = QString::number(byteSize);
        for (const QString &store : stores) {
            const QString p = queryMediaStorePath(
                resolver, store,
                QStringLiteral("_display_name=? AND _size=?"),
                {dispName, sizeStr});
            if (!p.isEmpty())
                return p;
        }
    }
#endif
    return {};
}

void AndroidUri::requestMediaReadPermissionsIfNeeded()
{
#ifdef Q_OS_ANDROID
    static std::atomic<bool> requested{false};
    if (requested.exchange(true))
        return;

    QNativeInterface::QAndroidApplication::runOnAndroidMainThread([] {
        QJniObject activity = QNativeInterface::QAndroidApplication::context();
        if (!activity.isValid())
            return;
        const int sdk = QNativeInterface::QAndroidApplication::sdkVersion();
        QStringList wanted;
        if (sdk >= 33) {
            wanted = {
                QStringLiteral("android.permission.READ_MEDIA_VIDEO"),
                QStringLiteral("android.permission.READ_MEDIA_IMAGES"),
                QStringLiteral("android.permission.READ_MEDIA_AUDIO")
            };
        } else {
            wanted = {QStringLiteral("android.permission.READ_EXTERNAL_STORAGE")};
        }

        QJniEnvironment env;
        QStringList missing;
        for (const QString &perm : std::as_const(wanted)) {
            const jint state = activity.callMethod<jint>(
                "checkSelfPermission", "(Ljava/lang/String;)I",
                QJniObject::fromString(perm).object<jstring>());
            if (env.checkAndClearExceptions() || state != 0) // PackageManager.PERMISSION_GRANTED
                missing.append(perm);
        }
        if (missing.isEmpty())
            return;

        jclass stringClass = env->FindClass("java/lang/String");
        if (!stringClass) {
            env.checkAndClearExceptions();
            return;
        }
        jobjectArray permArray = env->NewObjectArray(missing.size(), stringClass, nullptr);
        for (int i = 0; i < missing.size(); ++i) {
            env->SetObjectArrayElement(
                permArray, i, QJniObject::fromString(missing.at(i)).object<jstring>());
        }
        constexpr jint kReqMediaRead = 0x4473;
        activity.callMethod<void>("requestPermissions", "([Ljava/lang/String;I)V",
                                  permArray, kReqMediaRead);
        env.checkAndClearExceptions();
        env->DeleteLocalRef(permArray);
        env->DeleteLocalRef(stringClass);
    });
#endif
}

qint64 AndroidUri::copyFdFast(int srcFd, int dstFd)
{
#ifdef Q_OS_ANDROID
    if (srcFd < 0 || dstFd < 0)
        return -1;
    qint64 total = 0;
    // Try zero-copy kernel sendfile first (up to 64 MiB per call to stay responsive).
    constexpr size_t kSendChunk = 64 * 1024 * 1024;
    bool trySendfile = true;
    while (trySendfile) {
        const ssize_t n = ::sendfile(dstFd, srcFd, nullptr, kSendChunk);
        if (n > 0) {
            total += n;
            continue;
        }
        if (n == 0)
            return total;
        if (errno == EINTR)
            continue;
        if (errno == EINVAL || errno == ENOSYS || errno == EBADF || errno == ESPIPE) {
            trySendfile = false;
            break;
        }
        return -1;
    }

    // Fallback: single 8 MiB userspace buffer when provider fd is a pipe/virtual stream.
    constexpr size_t kBufSize = 8 * 1024 * 1024;
    QByteArray buf(static_cast<qsizetype>(kBufSize), Qt::Uninitialized);
    while (true) {
        const ssize_t nRead = ::read(srcFd, buf.data(), kBufSize);
        if (nRead == 0)
            break;
        if (nRead < 0) {
            if (errno == EINTR)
                continue;
            return -1;
        }
        ssize_t written = 0;
        while (written < nRead) {
            const ssize_t nWrite = ::write(dstFd, buf.constData() + written,
                                           static_cast<size_t>(nRead - written));
            if (nWrite < 0) {
                if (errno == EINTR)
                    continue;
                return -1;
            }
            written += nWrite;
        }
        total += nRead;
    }
    return total;
#else
    Q_UNUSED(srcFd);
    Q_UNUSED(dstFd);
    return -1;
#endif
}

void drift::android::acquireKeepScreenOn()
{
#ifdef Q_OS_ANDROID
    if (g_keepScreenOnHolders.fetch_add(1, std::memory_order_acq_rel) == 0)
        setKeepScreenOnFlag(true);
#endif
}

void drift::android::releaseKeepScreenOn()
{
#ifdef Q_OS_ANDROID
    if (g_keepScreenOnHolders.fetch_sub(1, std::memory_order_acq_rel) == 1)
        setKeepScreenOnFlag(false);
#endif
}
