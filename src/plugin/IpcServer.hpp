#pragma once

#include <functional>
#include <string>
#include <vector>
#include <wayland-server-core.h>

namespace MacNux {

class CIpcServer {
  public:
    using CommandHandler = std::function<std::string(const std::string& cmdLine)>;

    bool start(const std::string& socketPath, CommandHandler handler);
    void stop();
    void broadcast(const std::string& jsonLine);

  private:
    static int onListenEvent(int fd, uint32_t mask, void* data);
    static int onClientEvent(int fd, uint32_t mask, void* data);

    void acceptClients();
    void handleClientData(int fd);
    void removeClient(int fd);

    struct SClient {
        int              fd     = -1;
        wl_event_source* source = nullptr;
        std::string      rxBuf;
    };

    std::string          m_socketPath;
    int                  m_listenFd     = -1;
    wl_event_source*     m_listenSource = nullptr;
    CommandHandler       m_handler;
    std::vector<SClient> m_clients;
};

} // namespace MacNux
