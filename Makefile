CXX      := clang++
CXXFLAGS := -std=c++20 -O2 -Wall -Wextra -Icore/include

CORE_SRCS := $(wildcard core/src/*.cpp)
TEST_SRC  := core/tests/test_physics.cpp
TEST_BIN  := build/test_physics

GDEXT_SRC := gdext/src/billiards_gdext.cpp
GDEXT_LIB := godot/bin/libbilliards_gdext.macos.arm64.dylib
GDEXT_FLAGS := -dynamiclib -fPIC -arch arm64 -Igdext/include

ANDROID_NDK ?= $(HOME)/Library/Android/sdk/ndk/28.2.13676358
ANDROID_API ?= 24
ANDROID_CXX := $(ANDROID_NDK)/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android$(ANDROID_API)-clang++
GDEXT_ANDROID_LIB := godot/bin/libbilliards_gdext.android.arm64.so
GDEXT_ANDROID_FLAGS := -shared -fPIC -s -Wl,--export-dynamic -static-libstdc++ -Wl,-z,max-page-size=16384 -Igdext/include

TEX_SRC   := tools/bake_textures.mm
TEX_BIN   := build/bake_textures
TEX_FLAGS := -std=c++20 -O3 -Wall -Wextra -framework CoreGraphics -framework CoreText -framework ImageIO -framework Foundation

.PHONY: all test gdext android-arm64 textures clean

all: test gdext

test: $(TEST_BIN)
	./$(TEST_BIN)

$(TEST_BIN): $(CORE_SRCS) $(TEST_SRC)
	@mkdir -p $(dir $@)
	$(CXX) $(CXXFLAGS) $(CORE_SRCS) $(TEST_SRC) -o $@

gdext: $(GDEXT_LIB)

$(GDEXT_LIB): $(CORE_SRCS) $(GDEXT_SRC)
	@test -f $(GDEXT_SRC) || (echo "Error: $(GDEXT_SRC) not implemented yet (Stage 2)" && exit 1)
	@mkdir -p $(dir $@)
	$(CXX) $(CXXFLAGS) $(GDEXT_FLAGS) $(CORE_SRCS) $(GDEXT_SRC) -o $@

android-arm64: $(GDEXT_ANDROID_LIB)

$(GDEXT_ANDROID_LIB): $(CORE_SRCS) $(GDEXT_SRC)
	@test -x "$(ANDROID_CXX)" || (echo "Error: Android NDK compiler not found at $(ANDROID_CXX)" && exit 1)
	@mkdir -p $(dir $@)
	$(ANDROID_CXX) $(CXXFLAGS) $(GDEXT_ANDROID_FLAGS) $(CORE_SRCS) $(GDEXT_SRC) -o $@

textures: $(TEX_BIN)
	./$(TEX_BIN)

$(TEX_BIN): $(TEX_SRC)
	@mkdir -p $(dir $@)
	$(CXX) $(TEX_FLAGS) $(TEX_SRC) -o $@

clean:
	rm -rf build $(GDEXT_LIB) $(GDEXT_ANDROID_LIB)
