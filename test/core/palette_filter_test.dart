import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/editor/command_palette.dart';

void main() {
  PaletteCommand c(String cat, String label, {String kw = ''}) =>
      PaletteCommand(cat, label, Icons.circle, (_, _) {}, keywords: kw);

  test('every word must match, ignoring accents and case', () {
    final all = [
      c('Adicionar', 'Página'),
      c('Ir para', 'Configurações do app'),
      c('Página', 'perfil'),
      c('Comando', 'Salvar', kw: 'save'),
    ];
    expect(filterPalette(all, ''), all);
    expect(filterPalette(all, 'adicionar pagina').map((x) => x.label), ['Página']);
    expect(filterPalette(all, 'CONFIGURACOES').single.label, 'Configurações do app');
    expect(filterPalette(all, 'save').single.label, 'Salvar');
    expect(filterPalette(all, 'xyz'), isEmpty);
  });

  test('labels that start with the query come first', () {
    final all = [
      c('Inserir widget', 'ElevatedButton'),
      c('Inserir widget', 'Text'),
      c('Inserir widget', 'TextField'),
    ];
    expect(filterPalette(all, 'text').map((x) => x.label), ['Text', 'TextField']);
    expect(filterPalette(all, 'button').single.label, 'ElevatedButton');
  });
}
