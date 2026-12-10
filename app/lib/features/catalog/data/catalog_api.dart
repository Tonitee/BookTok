import '../../../core/backend_client.dart';
import 'catalog_models.dart';

class CatalogApi {
  const CatalogApi(this.client);
  final BackendClient client;

  Future<CatalogSearchResult> search(String query, CatalogKind kind, {int page = 1}) async {
    final json = await client.getJson('/api/catalog/search', {
      'q': query,
      'kind': kind.name,
      'page': '$page',
    });
    return CatalogSearchResult.fromJson(json);
  }

  Future<CatalogItem> item(String id) async =>
      CatalogItem.fromJson(await client.getJson('/api/catalog/items/${Uri.encodeComponent(id)}'));
}
