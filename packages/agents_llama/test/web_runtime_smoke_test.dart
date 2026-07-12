@TestOn('browser')
library;

import 'package:agents_llama/agents_llama.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web runtime uses the packaged WASM asset path', () {
    expect(createLlamaRuntime(), isA<LlamaRuntime>());
    expect(
      llamaWasmAssetPath,
      'assets/packages/agents_llama/lib/assets/wasm/wllama.wasm',
    );
  });
}
