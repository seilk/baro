# make install              Hy-MT3-7B, the most natural English (5.1 GB)
# make install MODEL=1.8B   Hy-MT3-1.8B, faster and lighter (1.3 GB)
MODEL     ?= 7B

APP       := build/Baro.app
METHODS   := $(HOME)/Library/Input Methods
INSTALLED := $(METHODS)/Baro.app
SUPPORT   := $(HOME)/Library/Application Support/Baro
LLAMA     := build/llama/build-apple/llama.xcframework/macos-arm64_x86_64
SWIFTC    := swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -F $(LLAMA) -framework llama -Xlinker -rpath -Xlinker

URL_7B    := https://huggingface.co/tencent/Hy-MT3-7B-GGUF/resolve/4447cb3fa166b0a9b7219fe942a7fa979ac46423/Hy-MT3-7B-Q4_K_M.gguf
SHA_7B    := e08a5098918c6615e1a84fbe714637237bfdc832e17761bdde4bb65878eb17c9
URL_1.8B  := https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/02969629feae5b30a9c084179517a5de188f8862/Hy-MT3-1.8B-Q4_K_M.gguf
SHA_1.8B  := bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942
LLAMA_URL := https://github.com/ggml-org/llama.cpp/releases/download/b13793/llama-b13793-xcframework.zip
LLAMA_SHA := 36e8698cdc81cd0872ee72afa26cbc04e8986bbfdb2e35b486c1208f9063142a

.PHONY: app test bench install uninstall key
app: $(APP)/Contents/_CodeSignature

$(APP)/Contents/_CodeSignature: $(wildcard Sources/*.swift Resources/*) Tools/icon.swift Tools/sign.sh build/llama
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(APP)/Contents/Frameworks
	cp Resources/Info.plist $(APP)/Contents/
	swift Tools/icon.swift $(APP)/Contents/Resources/icon.pdf
	ditto --arch arm64 $(LLAMA)/llama.framework $(APP)/Contents/Frameworks/llama.framework
	$(SWIFTC) @executable_path/../Frameworks Sources/*.swift -o $(APP)/Contents/MacOS/Baro
	Tools/sign.sh $(APP)
	touch $@

build/model-%.gguf:
	curl -fL --create-dirs -C - -o $@.part $(URL_$*)
	echo "$(SHA_$*)  $@.part" | shasum -a 256 -c
	mv $@.part $@

build/llama:
	curl -fL --create-dirs -o $@.zip $(LLAMA_URL)
	echo "$(LLAMA_SHA)  $@.zip" | shasum -a 256 -c
	unzip -q $@.zip -d $@

test: build/llama
	$(SWIFTC) $(CURDIR)/$(LLAMA) $(filter-out Sources/main.swift,$(wildcard Sources/*.swift)) Tests/*.swift -o build/tests
	build/tests

# How long Baro itself takes, without the model and the network
bench: build/llama
	$(SWIFTC) $(CURDIR)/$(LLAMA) $(filter-out Sources/main.swift,$(wildcard Sources/*.swift)) Tests/Field.swift Bench/main.swift -o build/bench
	build/bench

# The model stays outside of the app. That leaves macOS little to check after an update, so Baro is only gone for a moment.
install: app build/model-$(MODEL).gguf
	mkdir -p "$(METHODS)" "$(SUPPORT)"
	[ -f "$(SUPPORT)/Hy-MT3-$(MODEL).gguf" ] || cp -c build/model-$(MODEL).gguf "$(SUPPORT)/Hy-MT3-$(MODEL).gguf"
	touch "$(SUPPORT)/Hy-MT3-$(MODEL).gguf"  # Baro takes the newest one
	swift Tools/inputsource.swift chosen > build/chosen
	rm -rf "$(INSTALLED)"
	cp -cR $(APP) "$(INSTALLED)"
	-pkill -x Baro
	open -g "$(INSTALLED)"  # macOS would only start it at the next text field, too late for a PDF
	swift Tools/inputsource.swift add "$(INSTALLED)" $$(cat build/chosen)
	"$(INSTALLED)/Contents/MacOS/Baro" translate "준비됐어요!" -writer local  # the first run compiles the GPU code, which takes a while

# Asks for the Letsur key without showing it. An empty one removes the key.
key:
	@printf "Letsur API key: "; stty -echo 2>/dev/null; read -r key; stty echo 2>/dev/null; echo; \
		printf '%s\n' "$$key" | "$(INSTALLED)/Contents/MacOS/Baro" key
	-pkill -x Baro
	open -g "$(INSTALLED)"

uninstall:
	swift Tools/inputsource.swift remove "$(INSTALLED)"
	-pkill -x Baro
	rm -rf "$(INSTALLED)"
	rm -rf "$(HOME)/Library/Caches/dev.baro.inputmethod.Baro" "$(HOME)/Library/Application Support/Baro"
