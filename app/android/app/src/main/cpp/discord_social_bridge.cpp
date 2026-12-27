#include <jni.h>
#include <android/log.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>

#define DISCORDPP_IMPLEMENTATION
#include "discordpp.h"

#define LOG_TAG "ArgonDiscordSocial"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGW(...) __android_log_print(ANDROID_LOG_WARN, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {

struct PendingActivity {
    uint64_t appId = 0;
    std::string name;
    int type = 2;
    int statusDisplayType = 0;
    std::string details;
    std::string state;
    std::string largeImage;
    std::string largeText;
    std::string smallImage;
    std::string smallText;
    int64_t startSec = 0;
    int64_t endSec = 0;
    std::string buttonLabel;
    std::string buttonUrl;
};

JavaVM* g_jvm = nullptr;
jclass g_bridgeClass = nullptr;
jmethodID g_onTokensUpdatedMethod = nullptr;
jmethodID g_onAuthCompletedMethod = nullptr;

std::mutex g_mutex;
std::shared_ptr<discordpp::Client> g_client;
uint64_t g_appId = 0;
uint64_t g_generation = 0;
std::string g_status = "DISCONNECTED";
std::string g_lastRpcDetail;
bool g_sdkConnected = false;
bool g_oauthMode = false;
bool g_authInFlight = false;

std::optional<PendingActivity> g_pendingActivity;
bool g_retryScheduled = false;
int g_retryCount = 0;
std::chrono::steady_clock::time_point g_retryAt;

std::mutex g_pumpMutex;
std::condition_variable g_pumpCv;
std::atomic<bool> g_pumpRunning{false};
std::thread g_pumpThread;

std::string jstringToStd(JNIEnv* env, jstring s) {
    if (!s) return {};
    const char* chars = env->GetStringUTFChars(s, nullptr);
    if (!chars) return {};
    std::string out(chars);
    env->ReleaseStringUTFChars(s, chars);
    return out;
}

void cacheJniBridgeLocked(JNIEnv* env, jobject thiz) {
    if (!env) return;
    if (!g_jvm) {
        env->GetJavaVM(&g_jvm);
    }
    if (!g_bridgeClass && thiz) {
        jclass localCls = env->GetObjectClass(thiz);
        if (localCls) {
            g_bridgeClass = reinterpret_cast<jclass>(env->NewGlobalRef(localCls));
            env->DeleteLocalRef(localCls);
            if (g_bridgeClass) {
                g_onTokensUpdatedMethod = env->GetStaticMethodID(
                    g_bridgeClass,
                    "onNativeTokensUpdated",
                    "(Ljava/lang/String;Ljava/lang/String;J)V");
                g_onAuthCompletedMethod = env->GetStaticMethodID(
                    g_bridgeClass,
                    "onNativeAuthCompleted",
                    "(ZLjava/lang/String;)V");
                if (env->ExceptionCheck()) {
                    env->ExceptionClear();
                }
            }
        }
    }
}

void notifyTokensUpdatedJava(const std::string& accessToken,
                             const std::string& refreshToken,
                             int64_t expiresInSec) {
    JavaVM* vm = g_jvm;
    jclass cls = g_bridgeClass;
    jmethodID mid = g_onTokensUpdatedMethod;
    if (!vm || !cls || !mid) return;

    JNIEnv* env = nullptr;
    bool attached = false;
    jint res = vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
    if (res == JNI_EDETACHED) {
        if (vm->AttachCurrentThread(&env, nullptr) != JNI_OK) {
            return;
        }
        attached = true;
    } else if (res != JNI_OK || !env) {
        return;
    }

    jstring jAccess = env->NewStringUTF(accessToken.c_str());
    jstring jRefresh = env->NewStringUTF(refreshToken.c_str());
    env->CallStaticVoidMethod(cls, mid, jAccess, jRefresh, static_cast<jlong>(expiresInSec));
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }
    if (jAccess) env->DeleteLocalRef(jAccess);
    if (jRefresh) env->DeleteLocalRef(jRefresh);

    if (attached) {
        vm->DetachCurrentThread();
    }
}

void notifyAuthCompletedJava(bool success, const std::string& message) {
    JavaVM* vm = g_jvm;
    jclass cls = g_bridgeClass;
    jmethodID mid = g_onAuthCompletedMethod;
    if (!vm || !cls || !mid) return;

    JNIEnv* env = nullptr;
    bool attached = false;
    jint res = vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
    if (res == JNI_EDETACHED) {
        if (vm->AttachCurrentThread(&env, nullptr) != JNI_OK) {
            return;
        }
        attached = true;
    } else if (res != JNI_OK || !env) {
        return;
    }

    jstring jMsg = env->NewStringUTF(message.c_str());
    env->CallStaticVoidMethod(cls, mid, success ? JNI_TRUE : JNI_FALSE, jMsg);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }
    if (jMsg) env->DeleteLocalRef(jMsg);

    if (attached) {
        vm->DetachCurrentThread();
    }
}

discordpp::Activity buildActivity(const PendingActivity& p) {
    discordpp::Activity activity{};
    activity.SetName(p.name.empty() ? "ArgonMusic" : p.name);
    activity.SetType(static_cast<discordpp::ActivityTypes>(p.type));
    activity.SetStatusDisplayType(
        static_cast<discordpp::StatusDisplayTypes>(p.statusDisplayType));
    activity.SetSupportedPlatforms(
        static_cast<discordpp::ActivityGamePlatforms>(
            static_cast<int>(discordpp::ActivityGamePlatforms::Desktop) |
            static_cast<int>(discordpp::ActivityGamePlatforms::Android)));

    if (!p.details.empty()) {
        activity.SetDetails(p.details);
    }
    if (!p.state.empty()) {
        activity.SetState(p.state);
    }

    if (!p.largeImage.empty() || !p.smallImage.empty()) {
        discordpp::ActivityAssets assets{};
        if (!p.largeImage.empty()) assets.SetLargeImage(p.largeImage);
        if (!p.largeText.empty()) assets.SetLargeText(p.largeText);
        if (!p.smallImage.empty()) assets.SetSmallImage(p.smallImage);
        if (!p.smallText.empty()) assets.SetSmallText(p.smallText);
        activity.SetAssets(std::move(assets));
    }

    if (p.startSec > 0) {
        discordpp::ActivityTimestamps ts{};
        ts.SetStart(static_cast<uint64_t>(p.startSec));
        if (p.endSec > p.startSec) {
            ts.SetEnd(static_cast<uint64_t>(p.endSec));
        }
        activity.SetTimestamps(std::move(ts));
    }

    if (!p.buttonLabel.empty() && !p.buttonUrl.empty()) {
        discordpp::ActivityButton btn{};
        btn.SetLabel(p.buttonLabel);
        btn.SetUrl(p.buttonUrl);
        activity.AddButton(std::move(btn));
    }

    return activity;
}

bool containsInsensitive(const std::string& haystack, const std::string& needle) {
    if (needle.empty() || haystack.size() < needle.size()) return false;
    for (size_t i = 0; i <= haystack.size() - needle.size(); ++i) {
        bool match = true;
        for (size_t j = 0; j < needle.size(); ++j) {
            char a = haystack[i + j];
            char b = needle[j];
            if (a >= 'A' && a <= 'Z') a = static_cast<char>(a - 'A' + 'a');
            if (b >= 'A' && b <= 'Z') b = static_cast<char>(b - 'A' + 'a');
            if (a != b) {
                match = false;
                break;
            }
        }
        if (match) return true;
    }
    return false;
}

void dispatchRichPresenceLocked(const PendingActivity& payload, uint64_t expectedGen) {
    if (!g_client || g_generation != expectedGen) return;

    discordpp::Activity activity = buildActivity(payload);
    g_client->UpdateRichPresence(
        std::move(activity),
        [expectedGen](discordpp::ClientResult result) {
            std::lock_guard<std::mutex> cbLock(g_mutex);
            if (g_generation != expectedGen) return;
            if (result.Successful()) {
                g_status = g_sdkConnected ? "CONNECTED_OAUTH" : "CONNECTED";
                g_retryScheduled = false;
                g_retryCount = 0;
                g_pendingActivity.reset();
                LOGI("UpdateRichPresence succeeded (status=%s)", g_status.c_str());
                return;
            }

            const std::string err = result.Error();
            LOGW("UpdateRichPresence callback failed (retry=%d, detail=%s): %s",
                 g_retryCount, g_lastRpcDetail.c_str(), err.c_str());

            const bool isTransientDisconnect =
                !g_sdkConnected &&
                (err.empty() || containsInsensitive(err, "disconnected"));

            // If the installed Discord Android app doesn't expose IDiscordRpcService,
            // don't spin retries or show cryptic RPC manager text.
            if (containsInsensitive(g_lastRpcDetail, "Discord client not installed") &&
                !g_oauthMode) {
                g_retryScheduled = false;
                g_status = "RPC_SERVICE_UNAVAILABLE";
                return;
            }

            if (isTransientDisconnect && g_pendingActivity.has_value() && g_retryCount < 3) {
                g_retryCount++;
                const int delayMs = (g_retryCount == 1) ? 600 : (g_retryCount == 2 ? 1500 : 3000);
                g_retryAt = std::chrono::steady_clock::now() + std::chrono::milliseconds(delayMs);
                g_retryScheduled = true;
                g_status = "CONNECTING";
                if (g_client && g_appId != 0 && !g_oauthMode) {
                    try {
                        g_client->SetApplicationId(g_appId);
                    } catch (...) {
                    }
                }
                return;
            }

            g_retryScheduled = false;
            if (!g_lastRpcDetail.empty() &&
                (containsInsensitive(g_lastRpcDetail, "bindService") ||
                 containsInsensitive(g_lastRpcDetail, "handshake"))) {
                g_status = "ERROR: " + g_lastRpcDetail;
            } else if (err.empty()) {
                g_status = "DISCORD_NOT_RUNNING";
            } else {
                g_status = "ERROR: " + err;
            }
        });
}

void startPumpLocked() {
    if (g_pumpRunning.load()) return;
    g_pumpRunning.store(true);
    g_pumpThread = std::thread([]() {
        LOGI("Discord Social SDK callback pump started");
        while (g_pumpRunning.load()) {
            // Never hold g_mutex across discordpp::RunCallbacks() so callbacks can safely lock g_mutex.
            try {
                discordpp::RunCallbacks();
            } catch (const std::exception& e) {
                LOGW("RunCallbacks note: %s", e.what());
            } catch (...) {
            }

            {
                std::lock_guard<std::mutex> lock(g_mutex);
                if (g_retryScheduled && g_pendingActivity.has_value() && g_client &&
                    std::chrono::steady_clock::now() >= g_retryAt) {
                    g_retryScheduled = false;
                    PendingActivity copy = *g_pendingActivity;
                    uint64_t gen = g_generation;
                    dispatchRichPresenceLocked(copy, gen);
                }
            }

            std::unique_lock<std::mutex> waitLock(g_pumpMutex);
            g_pumpCv.wait_for(waitLock, std::chrono::milliseconds(50), []() {
                return !g_pumpRunning.load();
            });
        }
        LOGI("Discord Social SDK callback pump stopped");
    });
}

void wakePump() {
    g_pumpCv.notify_one();
}

void stopPump() {
    if (!g_pumpRunning.exchange(false)) return;
    g_pumpCv.notify_all();
    if (g_pumpThread.joinable()) {
        g_pumpThread.join();
    }
}

bool ensureClientLocked(uint64_t appId) {
    if (appId == 0) {
        g_status = "MISSING_APP_ID";
        return false;
    }
    if (g_client && g_appId == appId) {
        return true;
    }

    try {
        if (g_client) {
            try {
                g_client->ClearRichPresence();
                if (g_sdkConnected) {
                    g_client->Disconnect();
                }
            } catch (...) {
            }
            g_client.reset();
        }

        g_generation++;
        const uint64_t gen = g_generation;
        g_sdkConnected = false;
        g_oauthMode = false;
        g_lastRpcDetail.clear();
        g_retryScheduled = false;
        g_retryCount = 0;

        discordpp::ClientCreateOptions opts{};
        opts.SetExperimentalAndroidPreventCommsForBluetooth(true);
        auto client = std::make_shared<discordpp::Client>(std::move(opts));
        client->SetApplicationId(appId);

        client->AddLogCallback(
            [gen](std::string message, discordpp::LoggingSeverity severity) {
                if (severity == discordpp::LoggingSeverity::Error) {
                    LOGE("[SDK] %s", message.c_str());
                } else if (severity == discordpp::LoggingSeverity::Warning) {
                    LOGW("[SDK] %s", message.c_str());
                } else {
                    LOGI("[SDK] %s", message.c_str());
                }

                std::lock_guard<std::mutex> lock(g_mutex);
                if (g_generation != gen) return;
                if (containsInsensitive(message, "Discord client not installed") ||
                    containsInsensitive(message, "bindService") ||
                    containsInsensitive(message, "handshake") ||
                    containsInsensitive(message, "RPC connection closed") ||
                    containsInsensitive(message, "RPC manager reset") ||
                    containsInsensitive(message, "RPC failed") ||
                    containsInsensitive(message, "RPC Connect error")) {
                    g_lastRpcDetail = message;
                } else if (containsInsensitive(message, "RPC manager received READY")) {
                    g_lastRpcDetail.clear();
                }
            },
            discordpp::LoggingSeverity::Info);

        client->SetStatusChangedCallback(
            [gen](discordpp::Client::Status status,
                  discordpp::Client::Error error,
                  int32_t errorDetail) {
                std::lock_guard<std::mutex> lock(g_mutex);
                if (g_generation != gen) return;

                LOGI("Client status changed: status=%d error=%d detail=%d",
                     static_cast<int>(status),
                     static_cast<int>(error),
                     static_cast<int>(errorDetail));

                if (status == discordpp::Client::Status::Ready) {
                    g_sdkConnected = true;
                    g_status = "CONNECTED_OAUTH";
                    if (g_pendingActivity.has_value()) {
                        PendingActivity copy = *g_pendingActivity;
                        dispatchRichPresenceLocked(copy, gen);
                    }
                } else if (status == discordpp::Client::Status::Connecting ||
                           status == discordpp::Client::Status::Reconnecting ||
                           status == discordpp::Client::Status::Connected) {
                    g_sdkConnected = false;
                    if (g_oauthMode) {
                        g_status = "CONNECTING";
                    }
                } else if (status == discordpp::Client::Status::Disconnected) {
                    g_sdkConnected = false;
                    if (g_oauthMode) {
                        std::string errStr = discordpp::Client::ErrorToString(error);
                        g_status = (error == discordpp::Client::Error::None)
                            ? "DISCONNECTED"
                            : ("ERROR: " + errStr);
                    }
                }
            });

        g_client = std::move(client);
        g_appId = appId;
        g_status = "READY";
        startPumpLocked();
        wakePump();
        LOGI("Initialized Discord Social SDK client for appId=%llu (gen=%llu)",
             static_cast<unsigned long long>(appId),
             static_cast<unsigned long long>(gen));
        return true;
    } catch (const std::exception& e) {
        g_status = std::string("ERROR: ") + e.what();
        LOGE("Discord Social SDK init failed: %s", e.what());
        return false;
    } catch (...) {
        g_status = "ERROR: Unknown init failure";
        LOGE("Discord Social SDK init failed with unknown exception");
        return false;
    }
}

void connectWithTokenLocked(std::shared_ptr<discordpp::Client> client,
                            uint64_t gen,
                            const std::string& accessToken) {
    g_oauthMode = true;
    g_status = "CONNECTING";
    client->UpdateToken(
        discordpp::AuthorizationTokenType::Bearer,
        accessToken,
        [client, gen](discordpp::ClientResult result) {
            std::lock_guard<std::mutex> lock(g_mutex);
            if (g_generation != gen || g_client != client) return;
            if (result.Successful()) {
                LOGI("UpdateToken succeeded; calling Client::Connect()");
                try {
                    client->Connect();
                } catch (const std::exception& e) {
                    g_status = std::string("ERROR: ") + e.what();
                    LOGE("Client::Connect exception: %s", e.what());
                }
            } else {
                const std::string err = result.Error();
                g_status = err.empty() ? "OAUTH_TOKEN_INVALID" : ("ERROR: " + err);
                LOGW("UpdateToken failed: %s", g_status.c_str());
            }
        });
}

}  // namespace

extern "C" {

JNIEXPORT jboolean JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeInit(
    JNIEnv* env,
    jobject thiz,
    jlong appId) {
    std::lock_guard<std::mutex> lock(g_mutex);
    cacheJniBridgeLocked(env, thiz);
    return ensureClientLocked(static_cast<uint64_t>(appId)) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeConnectWithTokens(
    JNIEnv* env,
    jobject thiz,
    jlong appId,
    jstring jAccessToken,
    jstring jRefreshToken,
    jboolean needsRefresh) {
    const std::string accessToken = jstringToStd(env, jAccessToken);
    const std::string refreshToken = jstringToStd(env, jRefreshToken);

    std::lock_guard<std::mutex> lock(g_mutex);
    cacheJniBridgeLocked(env, thiz);
    const uint64_t uid = static_cast<uint64_t>(appId);
    if (!ensureClientLocked(uid)) {
        return JNI_FALSE;
    }

    auto client = g_client;
    const uint64_t gen = g_generation;
    if (g_sdkConnected || g_oauthMode) {
        return JNI_TRUE;
    }

    if ((needsRefresh == JNI_TRUE || accessToken.empty()) && !refreshToken.empty()) {
        g_oauthMode = true;
        g_status = "CONNECTING";
        client->RefreshToken(
            uid,
            refreshToken,
            [client, gen, accessToken](discordpp::ClientResult result,
                                       std::string newAccess,
                                       std::string newRefresh,
                                       discordpp::AuthorizationTokenType /*tokenType*/,
                                       int32_t expiresIn,
                                       std::string /*scopes*/) {
                if (result.Successful() && !newAccess.empty()) {
                    notifyTokensUpdatedJava(newAccess, newRefresh, expiresIn);
                    std::lock_guard<std::mutex> lock(g_mutex);
                    if (g_generation != gen || g_client != client) return;
                    connectWithTokenLocked(client, gen, newAccess);
                } else {
                    LOGW("RefreshToken failed: %s", result.Error().c_str());
                    std::lock_guard<std::mutex> lock(g_mutex);
                    if (g_generation != gen || g_client != client) return;
                    if (!accessToken.empty()) {
                        connectWithTokenLocked(client, gen, accessToken);
                    } else {
                        g_oauthMode = false;
                        g_status = "OAUTH_EXPIRED";
                        notifyTokensUpdatedJava("", "", 0);
                    }
                }
            });
        wakePump();
        return JNI_TRUE;
    }

    if (!accessToken.empty()) {
        connectWithTokenLocked(client, gen, accessToken);
        wakePump();
        return JNI_TRUE;
    }

    return JNI_TRUE;
}

JNIEXPORT jboolean JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeAuthorize(
    JNIEnv* env,
    jobject thiz,
    jlong appId) {
    std::shared_ptr<discordpp::Client> client;
    uint64_t gen = 0;
    const uint64_t uid = static_cast<uint64_t>(appId);

    {
        std::lock_guard<std::mutex> lock(g_mutex);
        cacheJniBridgeLocked(env, thiz);
        if (!ensureClientLocked(uid)) {
            return JNI_FALSE;
        }
        if (g_authInFlight) {
            return JNI_FALSE;
        }
        g_authInFlight = true;
        g_oauthMode = true;
        g_status = "CONNECTING";
        client = g_client;
        gen = g_generation;
    }

    try {
        auto verifier = std::make_shared<discordpp::AuthorizationCodeVerifier>(
            client->CreateAuthorizationCodeVerifier());
        discordpp::AuthorizationArgs args{};
        args.SetClientId(uid);
        args.SetScopes(discordpp::Client::GetDefaultPresenceScopes());
        args.SetCodeChallenge(verifier->Challenge());

        client->Authorize(
            std::move(args),
            [client, gen, uid, verifier](discordpp::ClientResult result,
                                         std::string code,
                                         std::string redirectUri) {
                if (!result.Successful() || code.empty()) {
                    const std::string err = result.Error().empty()
                        ? "Authorization cancelled"
                        : result.Error();
                    {
                        std::lock_guard<std::mutex> lock(g_mutex);
                        g_authInFlight = false;
                        if (g_generation == gen) {
                            g_oauthMode = false;
                            g_status = "OAUTH_CANCELLED";
                        }
                    }
                    notifyAuthCompletedJava(false, err);
                    return;
                }

                client->GetToken(
                    uid,
                    code,
                    verifier->Verifier(),
                    redirectUri,
                    [client, gen](discordpp::ClientResult tokenRes,
                                  std::string accessToken,
                                  std::string refreshToken,
                                  discordpp::AuthorizationTokenType /*tokenType*/,
                                  int32_t expiresIn,
                                  std::string /*scopes*/) {
                        if (!tokenRes.Successful() || accessToken.empty()) {
                            const std::string err = tokenRes.Error().empty()
                                ? "Token exchange failed"
                                : tokenRes.Error();
                            {
                                std::lock_guard<std::mutex> lock(g_mutex);
                                g_authInFlight = false;
                                if (g_generation == gen) {
                                    g_oauthMode = false;
                                    g_status = "ERROR: " + err;
                                }
                            }
                            notifyAuthCompletedJava(false, err);
                            return;
                        }

                        notifyTokensUpdatedJava(accessToken, refreshToken, expiresIn);
                        {
                            std::lock_guard<std::mutex> lock(g_mutex);
                            g_authInFlight = false;
                            if (g_generation != gen || g_client != client) {
                                notifyAuthCompletedJava(false, "Client reset");
                                return;
                            }
                            connectWithTokenLocked(client, gen, accessToken);
                        }
                        notifyAuthCompletedJava(true, "CONNECTED_OAUTH");
                    });
            });

        wakePump();
        return JNI_TRUE;
    } catch (const std::exception& e) {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_authInFlight = false;
        g_oauthMode = false;
        g_status = std::string("ERROR: ") + e.what();
        return JNI_FALSE;
    } catch (...) {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_authInFlight = false;
        g_oauthMode = false;
        g_status = "ERROR: Unknown auth error";
        return JNI_FALSE;
    }
}

JNIEXPORT void JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeUnlinkOAuth(
    JNIEnv* env,
    jobject thiz,
    jlong appId,
    jstring jAccessToken) {
    const std::string accessToken = jstringToStd(env, jAccessToken);
    std::lock_guard<std::mutex> lock(g_mutex);
    cacheJniBridgeLocked(env, thiz);
    g_oauthMode = false;
    g_sdkConnected = false;
    if (g_client) {
        try {
            g_client->ClearRichPresence();
            if (!accessToken.empty() && appId > 0) {
                g_client->RevokeToken(
                    static_cast<uint64_t>(appId),
                    accessToken,
                    [](discordpp::ClientResult /*res*/) {});
            }
            g_client->Disconnect();
        } catch (...) {
        }
    }
    g_status = "READY";
    wakePump();
}

JNIEXPORT jboolean JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeUpdateRichPresence(
    JNIEnv* env,
    jobject thiz,
    jlong appId,
    jstring jName,
    jint type,
    jint statusDisplayType,
    jstring jDetails,
    jstring jState,
    jstring jLargeImage,
    jstring jLargeText,
    jstring jSmallImage,
    jstring jSmallText,
    jlong startSec,
    jlong endSec,
    jstring jButtonLabel,
    jstring jButtonUrl) {
    PendingActivity payload{};
    payload.appId = static_cast<uint64_t>(appId);
    payload.name = jstringToStd(env, jName);
    payload.type = static_cast<int>(type);
    payload.statusDisplayType = static_cast<int>(statusDisplayType);
    payload.details = jstringToStd(env, jDetails);
    payload.state = jstringToStd(env, jState);
    payload.largeImage = jstringToStd(env, jLargeImage);
    payload.largeText = jstringToStd(env, jLargeText);
    payload.smallImage = jstringToStd(env, jSmallImage);
    payload.smallText = jstringToStd(env, jSmallText);
    payload.startSec = static_cast<int64_t>(startSec);
    payload.endSec = static_cast<int64_t>(endSec);
    payload.buttonLabel = jstringToStd(env, jButtonLabel);
    payload.buttonUrl = jstringToStd(env, jButtonUrl);

    std::lock_guard<std::mutex> lock(g_mutex);
    cacheJniBridgeLocked(env, thiz);
    if (!ensureClientLocked(payload.appId)) {
        return JNI_FALSE;
    }

    try {
        g_pendingActivity = payload;
        g_retryScheduled = false;
        g_retryCount = 0;

        if (g_oauthMode && !g_sdkConnected) {
            // Wait for Client::Connect() status Ready; SetStatusChangedCallback will flush g_pendingActivity.
            g_status = "CONNECTING";
            wakePump();
            return JNI_TRUE;
        }

        dispatchRichPresenceLocked(payload, g_generation);
        wakePump();
        return JNI_TRUE;
    } catch (const std::exception& e) {
        g_status = std::string("ERROR: ") + e.what();
        LOGE("UpdateRichPresence exception: %s", e.what());
        return JNI_FALSE;
    } catch (...) {
        g_status = "ERROR: Unknown presence error";
        return JNI_FALSE;
    }
}

JNIEXPORT void JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeClearRichPresence(
    JNIEnv* env,
    jobject thiz) {
    std::lock_guard<std::mutex> lock(g_mutex);
    cacheJniBridgeLocked(env, thiz);
    g_pendingActivity.reset();
    g_retryScheduled = false;
    g_retryCount = 0;
    if (g_client) {
        try {
            g_client->ClearRichPresence();
        } catch (...) {
        }
    }
    wakePump();
}

JNIEXPORT jstring JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeGetStatus(
    JNIEnv* env,
    jobject /*thiz*/) {
    std::lock_guard<std::mutex> lock(g_mutex);
    return env->NewStringUTF(g_status.c_str());
}

JNIEXPORT void JNICALL
Java_com_argonmusic_argonmusic_DiscordSocialBridge_nativeShutdown(
    JNIEnv* /*env*/,
    jobject /*thiz*/) {
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_generation++;
        g_pendingActivity.reset();
        g_retryScheduled = false;
        g_retryCount = 0;
        g_authInFlight = false;
        if (g_client) {
            try {
                g_client->ClearRichPresence();
                if (g_sdkConnected) {
                    g_client->Disconnect();
                }
            } catch (...) {
            }
            g_client.reset();
        }
        g_sdkConnected = false;
        g_oauthMode = false;
        g_appId = 0;
        g_status = "DISCONNECTED";
        g_lastRpcDetail.clear();
    }
    // Join outside g_mutex so any callback running inside RunCallbacks() cannot deadlock.
    stopPump();
}

}  // extern "C"
