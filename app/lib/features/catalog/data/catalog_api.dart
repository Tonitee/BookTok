import '../../../core/backend_client.dart';
import 'catalog_models.dart';

class CatalogApi {
  const CatalogApi(this.client);
  final BackendClient client;

  /// [source] limita a uma fonte (prefixo do id, ex.: `ol`).
  Future<CatalogSearchResult> search(String query, CatalogKind kind, {int page = 1, String? source}) async {
    final json = await client.getJson('/api/catalog/search', {
      'q': query,
      'kind': kind.name,
      'page': '$page',
      'source': ?source,
    });
    return CatalogSearchResult.fromJson(json);
  }

  Future<CatalogItem> item(String id) async =>
      CatalogItem.fromJson(await client.getJson('/api/catalog/items/${Uri.encodeComponent(id)}'));
}
