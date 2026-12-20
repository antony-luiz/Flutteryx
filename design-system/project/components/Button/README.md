# Button

Três níveis de botão, todos com raio `radius-button`, altura mínima `size-control` e texto `control`.

- **Principal** (`FilledButton`): fundo `text`, texto `bg`, peso 600. No máximo um por área ("Salvar e aplicar", "Depurar").
- **Secundário** (`OutlinedButton`): transparente, borda `border-strong`, texto `text`. Ações ao lado da principal ("Build", "Trocar imagem…").
- **Terciário** (`TextButton`): só texto `text-secondary`, para adicionar itens ("+ Adicionar ação").
- **Ícone** (`IconButton`/`ToolButton`): 28×28, ícone `size-icon` em `text-secondary`, sempre com tooltip.

Desativado: o mesmo botão com opacidade reduzida. O botão principal nunca usa `accent`.
