import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'screens/professor_control.dart';
import 'screens/student_view.dart';

void main() {
  runApp(const ProviderScope(child: ClassPulseApp()));
}

class ClassPulseApp extends StatelessWidget {
  const ClassPulseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShadApp(
      title: 'ClassPulse',
      theme: ShadThemeData(
        brightness: Brightness.light,
        colorScheme: const ShadBlueColorScheme.light(),
      ),
      home: const RoleSelectScreen(),
      routes: {
        '/professor': (context) => const ProfessorControlScreen(),
        '/student': (context) => const StudentViewScreen(),
      },
    );
  }
}

class RoleSelectScreen extends StatelessWidget {
  const RoleSelectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: Center(
        child: ShadCard(
          width: 420,
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.school_outlined,
                size: 48,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'ClassPulse',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Real-time classroom engagement',
                style: theme.textTheme.muted,
              ),
              const SizedBox(height: 32),
              ShadButton(
                width: double.infinity,
                onPressed: () =>
                    Navigator.pushReplacementNamed(context, '/professor'),
                size: ShadButtonSize.lg,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.person_outline, size: 20),
                    SizedBox(width: 8),
                    Text('I am the Professor'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ShadButton.outline(
                width: double.infinity,
                onPressed: () =>
                    Navigator.pushReplacementNamed(context, '/student'),
                size: ShadButtonSize.lg,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.groups_outlined, size: 20),
                    SizedBox(width: 8),
                    Text('I am a Student'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
