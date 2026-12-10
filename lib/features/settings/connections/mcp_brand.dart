import '../../../core/widgets/brand_logo.dart';

Brand mcpBrand(String? key) =>
    Brand.values.where((brand) => brand.asset == key).firstOrNull ?? Brand.mcp;
