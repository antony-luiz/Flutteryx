// Ready-made pages and components offered when one is created ("Nova
// página" / "Novo componente"): the screens of the project templates, each
// with its picture (drawn by tool/model_previews.py). The chosen one is written
// into the open project straight from its code (model_import.dart).

import 'package:flutter/material.dart';

import '../../app/i18n.dart';

class PageModel {
  const PageModel(
    this.template,
    this.file,
    this.cls,
    this._name,
    this._description,
    this.icon, {
    this.component = false,
  });

  /// Project template it comes from (`assets/templates/<template>`).
  final String template;

  /// Its file inside the template's `lib/` (`pages/login_page.dart`).
  final String file;

  /// Its class (`LoginPage`).
  final String cls;
  final String _name;
  final String _description;
  final IconData icon;
  final bool component;

  String get name => tr(_name);
  String get description => tr(_description);

  /// Asset path of the template file.
  String get asset => 'assets/templates/$template/lib/$file';

  /// Its picture (light theme, sample data).
  String get preview =>
      'assets/model_previews/${template}_${file.split('/').last.replaceAll('.dart', '')}.png';
}

const pageModels = [
  PageModel(
    'dashboard',
    'pages/login_page.dart',
    'LoginPage',
    'Login',
    'E-mail, senha, entrar, esqueci a senha e criar conta',
    Icons.login,
  ),
  PageModel(
    'dashboard',
    'pages/signup_page.dart',
    'SignupPage',
    'Cadastro',
    'Nome, e-mail, senha e aceite dos termos',
    Icons.person_add_alt,
  ),
  PageModel(
    'dashboard',
    'pages/forgot_password_page.dart',
    'ForgotPasswordPage',
    'Esqueci a senha',
    'Pede o e-mail e envia o link de recuperação',
    Icons.lock_reset,
  ),
  PageModel(
    'tasks',
    'pages/onboarding_page.dart',
    'OnboardingPage',
    'Boas-vindas',
    'Apresentação do app com entrar e criar conta',
    Icons.waving_hand_outlined,
  ),
  PageModel(
    'dashboard',
    'pages/dashboard_page.dart',
    'DashboardPage',
    'Dashboard',
    'Cartões de números, gráfico e atividade recente',
    Icons.insights,
  ),
  PageModel(
    'dashboard',
    'pages/customers_page.dart',
    'CustomersPage',
    'Lista com busca',
    'Clientes com busca e filtro',
    Icons.people_outline,
  ),
  PageModel(
    'dashboard',
    'pages/customer_details_page.dart',
    'CustomerDetailsPage',
    'Detalhes',
    'Dados de um registro com ações',
    Icons.badge_outlined,
  ),
  PageModel(
    'shop',
    'pages/profile_page.dart',
    'ProfilePage',
    'Perfil',
    'Foto, dados da conta, opções e sair',
    Icons.account_circle_outlined,
  ),
  PageModel(
    'dashboard',
    'pages/settings_page.dart',
    'SettingsPage',
    'Configurações',
    'Notificações, tema escuro e outras opções',
    Icons.settings_outlined,
  ),
  PageModel(
    'shop',
    'pages/home_page.dart',
    'HomePage',
    'Catálogo de produtos',
    'Busca, categorias e grade de produtos',
    Icons.storefront,
  ),
  PageModel(
    'shop',
    'pages/product_page.dart',
    'ProductPage',
    'Produto',
    'Foto, preço, descrição e adicionar ao carrinho',
    Icons.sell_outlined,
  ),
  PageModel(
    'shop',
    'pages/cart_page.dart',
    'CartPage',
    'Carrinho',
    'Itens, quantidades, total e finalizar',
    Icons.shopping_cart_outlined,
  ),
  PageModel(
    'shop',
    'pages/checkout_page.dart',
    'CheckoutPage',
    'Pagamento',
    'Endereço, forma de pagamento e resumo',
    Icons.payments_outlined,
  ),
  PageModel(
    'shop',
    'pages/order_success_page.dart',
    'OrderSuccessPage',
    'Pedido concluído',
    'Confirmação com voltar ao início',
    Icons.check_circle_outline,
  ),
  PageModel(
    'tasks',
    'pages/home_page.dart',
    'HomePage',
    'Lista de tarefas',
    'Progresso do dia e tarefas para marcar',
    Icons.task_alt,
  ),
  PageModel(
    'tasks',
    'pages/new_task_page.dart',
    'NewTaskPage',
    'Formulário',
    'Campos, data, escolha de opção e salvar',
    Icons.edit_note,
  ),
  PageModel(
    'tasks',
    'pages/stats_page.dart',
    'StatsPage',
    'Estatísticas',
    'Números e gráfico de barras',
    Icons.bar_chart,
  ),
  PageModel(
    'finance',
    'pages/home_page.dart',
    'HomePage',
    'Finanças',
    'Saldo, receitas, despesas e gráfico da semana',
    Icons.account_balance_wallet_outlined,
  ),
  PageModel(
    'finance',
    'pages/transactions_page.dart',
    'TransactionsPage',
    'Extrato',
    'Lançamentos com filtro por tipo',
    Icons.receipt_long_outlined,
  ),
  PageModel(
    'booking',
    'pages/home_page.dart',
    'HomePage',
    'Serviços',
    'Saudação, profissionais e lista de serviços',
    Icons.spa_outlined,
  ),
  PageModel(
    'booking',
    'pages/service_page.dart',
    'ServicePage',
    'Agendar horário',
    'Escolha de dia e horário e confirmar',
    Icons.event_available_outlined,
  ),
  PageModel(
    'booking',
    'pages/bookings_page.dart',
    'BookingsPage',
    'Meus agendamentos',
    'Próximos e anteriores',
    Icons.calendar_month_outlined,
  ),
];

const componentModels = [
  PageModel(
    'dashboard',
    'components/stat_card.dart',
    'StatCard',
    'Cartão de número',
    'Título, valor, variação e ícone',
    Icons.query_stats,
    component: true,
  ),
  PageModel(
    'dashboard',
    'components/activity_tile.dart',
    'ActivityTile',
    'Item de atividade',
    'Ícone, texto e horário',
    Icons.history,
    component: true,
  ),
  PageModel(
    'dashboard',
    'components/customer_tile.dart',
    'CustomerTile',
    'Item de pessoa',
    'Foto, nome, e-mail e status',
    Icons.person_outline,
    component: true,
  ),
  PageModel(
    'shop',
    'components/product_card.dart',
    'ProductCard',
    'Cartão de produto',
    'Foto, nome, preço e favorito',
    Icons.shopping_bag_outlined,
    component: true,
  ),
  PageModel(
    'shop',
    'components/cart_item_tile.dart',
    'CartItemTile',
    'Item do carrinho',
    'Produto com mais e menos',
    Icons.add_shopping_cart,
    component: true,
  ),
  PageModel(
    'tasks',
    'components/task_tile.dart',
    'TaskTile',
    'Item de tarefa',
    'Caixa de marcar, título e data',
    Icons.check_box_outlined,
    component: true,
  ),
  PageModel(
    'tasks',
    'components/progress_card.dart',
    'ProgressCard',
    'Cartão de progresso',
    'Barra de progresso com contagem',
    Icons.donut_large,
    component: true,
  ),
  PageModel(
    'finance',
    'components/balance_card.dart',
    'BalanceCard',
    'Cartão de saldo',
    'Saldo com receitas e despesas',
    Icons.account_balance_outlined,
    component: true,
  ),
  PageModel(
    'finance',
    'components/transaction_tile.dart',
    'TransactionTile',
    'Item de lançamento',
    'Categoria, descrição e valor',
    Icons.swap_vert,
    component: true,
  ),
  PageModel(
    'booking',
    'components/service_card.dart',
    'ServiceCard',
    'Cartão de serviço',
    'Nome, duração, preço e agendar',
    Icons.content_cut,
    component: true,
  ),
  PageModel(
    'booking',
    'components/booking_tile.dart',
    'BookingTile',
    'Item de agendamento',
    'Serviço e data marcada',
    Icons.event_note,
    component: true,
  ),
];
