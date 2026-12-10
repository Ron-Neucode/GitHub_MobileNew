import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

Future<void> openTicketDeskSso(
  BuildContext context,
  Uri baseUri,
  String token,
) async {
  final form = web.document.createElement('form') as web.HTMLFormElement
    ..method = 'post'
    ..action = baseUri.resolve('/auth/onlium').toString();
  final input = web.document.createElement('input') as web.HTMLInputElement
    ..type = 'hidden'
    ..name = 'token'
    ..value = token;
  form.appendChild(input);
  web.document.body?.appendChild(form);
  form.submit();
  form.remove();
}
