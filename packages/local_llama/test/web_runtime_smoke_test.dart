@TestOn('browser')
library;

import 'package:local_llama/local_llama.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web runtime uses the packaged WASM asset path', () {
    expect(createLlamaRuntime(), isA<LlamaRuntime>());
    expect(
      llamaWasmAssetPath,
      'assets/packages/local_llama/lib/assets/wasm/wllama.wasm',
    );
  });
}
