import 'package:flutter/widgets.dart';

/// Futbol ekranının yerine basketbol ekranını çizen State: ortak ekranın
/// createState'inde tek satırla kullanılır; futbol State'i hiç kurulmaz
/// (akışlar, abonelikler açılmaz).
class BasketballRedirect<T extends StatefulWidget> extends State<T> {
  BasketballRedirect(this.builder);

  final Widget Function(T widget) builder;

  @override
  Widget build(BuildContext context) => builder(widget);
}
