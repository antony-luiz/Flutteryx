import 'package:flutter/material.dart';

/// Sample data shown by the template. Replace with your API or database.
class Service {
  const Service({
    required this.name,
    required this.description,
    required this.duration,
    required this.price,
    required this.icon,
  });

  final String name;
  final String description;
  final String duration;
  final String price;
  final IconData icon;
}

class Professional {
  const Professional({required this.name, required this.role, required this.rating});
  final String name;
  final String role;
  final String rating;
}

const services = [
  Service(
    name: 'Haircut',
    description: 'Wash, cut and finish with the stylist of your choice.',
    duration: '45 min',
    price: '\$ 35',
    icon: Icons.content_cut,
  ),
  Service(
    name: 'Manicure',
    description: 'Nail care, shaping and polish in the color you pick.',
    duration: '40 min',
    price: '\$ 22',
    icon: Icons.back_hand_outlined,
  ),
  Service(
    name: 'Massage',
    description: 'A relaxing full body massage with essential oils.',
    duration: '60 min',
    price: '\$ 60',
    icon: Icons.spa_outlined,
  ),
  Service(
    name: 'Skin care',
    description: 'Deep cleansing and hydration for every skin type.',
    duration: '50 min',
    price: '\$ 48',
    icon: Icons.face_retouching_natural,
  ),
];

const professionals = [
  Professional(name: 'Carla Mendes', role: 'Hair stylist', rating: '4.9'),
  Professional(name: 'Rafael Lima', role: 'Massage therapist', rating: '4.8'),
  Professional(name: 'Julia Prado', role: 'Nail artist', rating: '4.7'),
];

const days = ['Mon 12', 'Tue 13', 'Wed 14', 'Thu 15', 'Fri 16', 'Sat 17'];
const times = ['09:00', '10:30', '13:00', '14:30', '16:00', '17:30'];
