#include "IpcServer.hpp"

#include <algorithm>
#include <cerrno>
#include <fcntl.h>
#include <hyprland/src/Compositor.hpp>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

namespace MacNux {

namespace {
void setNonBlocking(int fd) {
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags >= 0)
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    int cflags = fcntl(fd, F_GETFD, 0);
    if (cflags >= 0)
        fcntl(fd, F_SETFD, cflags | FD_CLOEXEC);
}
} // namespace

bool CIpcServer::start(const std::string& socketPath, CommandHandler handler) {
    stop();
    m_socketPath = socketPath;
    m_handler    = std::move(handler);

    if (!g_pCompositor || !g_pCompositor->m_wlEventLoop)
        return false;

    ::unlink(m_socketPath.c_str());

    m_listenFd = ::socket(AF_UNIX, SOCK_STREAM, 0);
    if (m_listenFd < 0)
        return false;
    setNonBlocking(m_listenFd);

    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    if (m_socketPath.size() >= sizeof(addr.sun_path)) {
        ::close(m_listenFd);
        m_listenFd = -1;
        return false;
    }
    std::copy(m_socketPath.begin(), m_socketPath.end(), addr.sun_path);

    if (::bind(m_listenFd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0) {
        ::close(m_listenFd);
        m_listenFd = -1;
        return false;
    }

    if (::listen(m_listenFd, 16) < 0) {
        ::close(m_listenFd);
        m_listenFd = -1;
        ::unlink(m_socketPath.c_str());
        return false;
    }

    m_listenSource = wl_event_loop_add_fd(
        g_pCompositor->m_wlEventLoop,
        m_listenFd,
        WL_EVENT_READABLE,
        &CIpcServer::onListenEvent,
        this);

    if (!m_listenSource) {
        stop();
        return false;
    }

    return true;
}

void CIpcServer::stop() {
    for (auto& c : m_clients) {
        if (c.source)
            wl_event_source_remove(c.source);
        if (c.fd >= 0)
            ::close(c.fd);
    }
    m_clients.clear();

    if (m_listenSource) {
        wl_event_source_remove(m_listenSource);
        m_listenSource = nullptr;
    }
    if (m_listenFd >= 0) {
        ::close(m_listenFd);
        m_listenFd = -1;
    }
    if (!m_socketPath.empty()) {
        ::unlink(m_socketPath.c_str());
    }
}

void CIpcServer::broadcast(const std::string& jsonLine) {
    if (m_clients.empty())
        return;
    const std::string payload = jsonLine + "\n";
    std::vector<int> dead;
    for (const auto& c : m_clients) {
        if (c.fd < 0)
            continue;
        ssize_t n = ::send(c.fd, payload.data(), payload.size(), MSG_NOSIGNAL);
        if (n < 0 && errno != EAGAIN && errno != EWOULDBLOCK)
            dead.push_back(c.fd);
    }
    for (int fd : dead)
        removeClient(fd);
}

int CIpcServer::onListenEvent(int /*fd*/, uint32_t mask, void* data) {
    auto* self = static_cast<CIpcServer*>(data);
    if (self && (mask & WL_EVENT_READABLE))
        self->acceptClients();
    return 0;
}

int CIpcServer::onClientEvent(int fd, uint32_t mask, void* data) {
    auto* self = static_cast<CIpcServer*>(data);
    if (!self)
        return 0;
    if (mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR)) {
        self->removeClient(fd);
        return 0;
    }
    if (mask & WL_EVENT_READABLE)
        self->handleClientData(fd);
    return 0;
}

void CIpcServer::acceptClients() {
    if (m_listenFd < 0 || !g_pCompositor || !g_pCompositor->m_wlEventLoop)
        return;

    while (true) {
        int cfd = ::accept(m_listenFd, nullptr, nullptr);
        if (cfd < 0)
            break;
        setNonBlocking(cfd);
        wl_event_source* src = wl_event_loop_add_fd(
            g_pCompositor->m_wlEventLoop,
            cfd,
            WL_EVENT_READABLE | WL_EVENT_HANGUP | WL_EVENT_ERROR,
            &CIpcServer::onClientEvent,
            this);
        if (!src) {
            ::close(cfd);
            continue;
        }
        m_clients.push_back({cfd, src, {}});
    }
}

void CIpcServer::handleClientData(int fd) {
    char buf[2048];
    auto it = std::find_if(m_clients.begin(), m_clients.end(), [fd](const SClient& c) { return c.fd == fd; });
    if (it == m_clients.end())
        return;

    while (true) {
        ssize_t n = ::recv(fd, buf, sizeof(buf), 0);
        if (n > 0) {
            it->rxBuf.append(buf, static_cast<size_t>(n));
        } else if (n == 0) {
            removeClient(fd);
            return;
        } else {
            if (errno == EAGAIN || errno == EWOULDBLOCK)
                break;
            removeClient(fd);
            return;
        }
    }

    size_t pos = 0;
    while ((pos = it->rxBuf.find('\n')) != std::string::npos) {
        std::string line = it->rxBuf.substr(0, pos);
        it->rxBuf.erase(0, pos + 1);
        while (!line.empty() && (line.back() == '\r' || line.back() == ' '))
            line.pop_back();
        if (!line.empty() && m_handler) {
            std::string reply = m_handler(line);
            if (!reply.empty()) {
                reply.push_back('\n');
                ::send(fd, reply.data(), reply.size(), MSG_NOSIGNAL);
            }
        }
    }
}

void CIpcServer::removeClient(int fd) {
    auto it = std::find_if(m_clients.begin(), m_clients.end(), [fd](const SClient& c) { return c.fd == fd; });
    if (it == m_clients.end())
        return;
    if (it->source)
        wl_event_source_remove(it->source);
    if (it->fd >= 0)
        ::close(it->fd);
    m_clients.erase(it);
}

} // namespace MacNux
