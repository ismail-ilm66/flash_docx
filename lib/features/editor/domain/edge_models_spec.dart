/// v1.4 B2-1: the corner models for one page (files the worker opens).
/// [onlyA]: a phone too slow for both runs model A only (B2-1 time limit).
class EdgeModelsSpec {
  const EdgeModelsSpec({required this.pathA, required this.pathB, this.onlyA = false});
  final String pathA;
  final String pathB;
  final bool onlyA;
}
