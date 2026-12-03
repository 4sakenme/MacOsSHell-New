CXX ?= g++
CXXFLAGS = -fPIC -O2 -std=c++23 -Wall -Wextra -Wno-unused-parameter
LDFLAGS = -shared -Wl,-z,noexecstack
INCLUDES = $(shell pkg-config --cflags hyprland pixman-1 libdrm wayland-server)
LIBS = $(shell pkg-config --libs hyprland wayland-server) -lGLESv2 -ldl

ifneq ($(shell $(CXX) --version 2>/dev/null | grep -c 'Free Software Foundation'),0)
	CXXFLAGS += --no-gnu-unique
endif

TARGET = libmacnux_stage.so
SOURCES = main.cpp IpcServer.cpp StageRenderer.cpp StageManager.cpp TileSnapper.cpp
OBJ = $(SOURCES:.cpp=.o)
HEADERS = $(wildcard *.hpp)

all: $(TARGET)

%.o: %.cpp $(HEADERS)
	$(CXX) -c $(CXXFLAGS) $(INCLUDES) $< -o $@

$(TARGET): $(OBJ)
	$(CXX) $(LDFLAGS) $(OBJ) -o $@ $(LIBS)

clean:
	rm -f $(OBJ) $(TARGET)

.PHONY: all clean
