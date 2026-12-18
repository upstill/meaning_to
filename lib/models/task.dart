import 'dart:convert';
import 'dart:math';
import 'package:meaning_to/models/category.dart';
import 'package:meaning_to/utils/link_processor.dart';
import 'package:meaning_to/utils/api_client.dart';
import 'package:meaning_to/utils/guest_user_manager.dart';

class Task {
  final int id;
  final int categoryId;
  final String headline;
  final String? notes;
  final String?
      synopsis; // Auto-fetched description from links (JustWatch, etc.)
  final String ownerId;
  final DateTime createdAt;
  final DateTime? suggestibleAt;
  final DateTime? triggersAt;
  final int? deferral;
  final List<String>? links; // PostgreSQL array of link strings
  List<ProcessedLink>? processedLinks;
  final bool finished;
  final bool shared;
  final int? originalId;
  final bool dirty; // Track if task needs database update

  /// Priority on a 0–5 scale; [kNeutralPriority] (2) is neutral, below is
  /// "bad", above is "good". Hit Me prefers the highest available tier.
  final int priority;

  /// Number of times Hit Me has passed over this task since its priority was
  /// last set (or the downgrade prompt was last answered).
  final int hitCount;

  static const int kMinPriority = 0;
  static const int kMaxPriority = 5;
  static const int kNeutralPriority = 2;

  /// Hit Me passes on a high-priority task before offering to downgrade it.
  static const int kDowngradePromptHits = 3;

  /// hit_count is a Postgres smallint; never write past its range.
  static const int kMaxHitCount = 32767;

  static int clampPriority(int p) =>
      p < kMinPriority ? kMinPriority : (p > kMaxPriority ? kMaxPriority : p);

  // Static variables for current task management
  static Task? _currentTask;
  static List<Task>? _currentTaskSet;
  static Category? _currentCategory;
  static String? _currentUserId;

  // Getters
  static Task? get currentTask => _currentTask;
  static List<Task>? get currentTaskSet => _currentTaskSet;
  static Category? get currentCategory => _currentCategory;
  static String? get currentUserId => _currentUserId;

  Task({
    required this.id,
    required this.categoryId,
    required this.headline,
    this.notes,
    this.synopsis,
    required this.ownerId,
    required this.createdAt,
    this.suggestibleAt,
    this.triggersAt,
    this.deferral,
    this.links,
    this.processedLinks,
    required this.finished,
    this.shared = false,
    this.originalId,
    this.dirty = false, // Initialize as not dirty
    this.priority = kNeutralPriority,
    this.hitCount = 0,
  });

  /// Copy with selected fields replaced. Preserves every field (including
  /// priority, hitCount, synopsis, shared, originalId) not named.
  Task copyWith({
    int? categoryId,
    String? headline,
    String? notes,
    String? synopsis,
    DateTime? suggestibleAt,
    bool clearSuggestibleAt = false,
    DateTime? triggersAt,
    int? deferral,
    List<String>? links,
    List<ProcessedLink>? processedLinks,
    bool? finished,
    bool? shared,
    bool? dirty,
    int? priority,
    int? hitCount,
  }) {
    return Task(
      id: id,
      categoryId: categoryId ?? this.categoryId,
      headline: headline ?? this.headline,
      notes: notes ?? this.notes,
      synopsis: synopsis ?? this.synopsis,
      ownerId: ownerId,
      createdAt: createdAt,
      suggestibleAt:
          clearSuggestibleAt ? null : (suggestibleAt ?? this.suggestibleAt),
      triggersAt: triggersAt ?? this.triggersAt,
      deferral: deferral ?? this.deferral,
      links: links ?? this.links,
      processedLinks: processedLinks ?? this.processedLinks,
      finished: finished ?? this.finished,
      shared: shared ?? this.shared,
      originalId: originalId,
      dirty: dirty ?? this.dirty,
      priority: clampPriority(priority ?? this.priority),
      hitCount: hitCount ?? this.hitCount,
    );
  }

  /// Create a copy of this task with the dirty flag set to true
  Task markDirty() => copyWith(dirty: true);

  /// Create a copy of this task with the dirty flag set to false
  Task markClean() => copyWith(dirty: false);

  factory Task.fromJson(Map<String, dynamic> json) {
    List<String>? parseLinks(dynamic linksData) {
      // print(
      //     'Task.fromJson: parseLinks called with: $linksData (type: ${linksData.runtimeType})');

      if (linksData == null) {
        // print('Task.fromJson: linksData is null, returning null');
        return null;
      }

      // Handle PostgreSQL array (comes as List from Supabase)
      if (linksData is List) {
        // print(
        //     'Task.fromJson: linksData is List with ${linksData.length} items');
        return List<String>.from(linksData);
      }

      // Handle legacy JSON string format (for backward compatibility)
      if (linksData is String) {
        // print('Task.fromJson: linksData is String: "$linksData"');
        // Handle empty PostgreSQL array string representation
        if (linksData.trim() == '{}' || linksData.trim() == '[]') {
          // print('Task.fromJson: Empty array detected, returning empty list');
          return [];
        }
        try {
          // If it's a single HTML link, return it as is
          if (linksData.trim().startsWith('<a href="')) {
            // print('Task.fromJson: Single HTML link detected');
            return [linksData];
          }
          // Otherwise try to parse as JSON
          final decoded = jsonDecode(linksData) as List;
          // print(
          //     'Task.fromJson: Parsed JSON string to List with ${decoded.length} items');
          // Filter out null values and convert to strings
          final validLinks = decoded
              .where((item) => item != null)
              .map((item) => item.toString())
              .toList();
          return validLinks;
        } catch (e) {
          print('Error parsing links: $e');
          // If parsing fails, return the string as a single link
          return [linksData];
        }
      }

      // print(
      //     'Task.fromJson: linksData is neither List nor String, returning null');
      return null;
    }

    final links = parseLinks(json['links']);
    // print('Parsed links from JSON: $links');

    // Get suggestibleAt, preserving null if it's intentionally null
    // Only default to current time for legacy tasks that don't have this field set
    DateTime? suggestibleAt;
    if (json['suggestible_at'] != null) {
      suggestibleAt = DateTime.parse(json['suggestible_at'] as String);
    } else {
      // For tasks with null suggestible_at, preserve the null value
      // This allows new tasks to appear at the top of the list
      suggestibleAt = null;
      print('Preserving null suggestible_at for task ${json['headline']}');
    }

    // Create the task with the links
    final task = Task(
      id: json['id'] as int,
      categoryId: json['category_id'] as int,
      headline: json['headline'] as String? ?? 'Untitled Task',
      notes: json['notes'] as String?,
      synopsis: json['synopsis'] as String?,
      ownerId: json['owner_id'] as String? ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
      suggestibleAt: suggestibleAt,
      triggersAt: json['triggers_at'] != null
          ? DateTime.parse(json['triggers_at'] as String)
          : null,
      deferral: json['deferral'] as int?,
      links: links,
      processedLinks: null, // Will be processed when needed
      finished: json['finished'] as bool? ?? false,
      shared: json['shared'] as bool? ?? false,
      originalId: json['original_id'] as int?,
      dirty: false, // Tasks loaded from database are not dirty
      priority: clampPriority(
          (json['priority'] as num?)?.toInt() ?? kNeutralPriority),
      hitCount: ((json['hit_count'] as num?)?.toInt() ?? 0)
          .clamp(0, kMaxHitCount),
    );

    // Only update database for legacy tasks that needed suggestible_at set
    if (json['suggestible_at'] == null && suggestibleAt != null) {
      print('Updating suggestible_at to now for legacy task ${task.headline}');
      ApiClient.updateTaskSuggestibleAt(
          task.id, suggestibleAt.toIso8601String());
    }

    return task;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'category_id': categoryId,
      'headline': headline,
      'notes': notes,
      'synopsis': synopsis,
      'owner_id': ownerId,
      'created_at': createdAt.toIso8601String(),
      'suggestible_at': suggestibleAt?.toIso8601String(),
      'triggers_at': triggersAt?.toIso8601String(),
      'deferral': deferral,
      'links': links, // PostgreSQL array - no JSON encoding needed
      'finished': finished,
      'shared': shared,
      'original_id': originalId,
      'dirty': dirty, // Include dirty flag in JSON
      'priority': priority,
      'hit_count': hitCount,
    };
  }

  // Clear the cache
  static void clearCache() {
    _currentTask = null;
    _currentTaskSet = null;
    _currentCategory = null;
    _currentUserId = null;
  }

  /// Updates the current task in the cache if it matches the given task ID.
  /// Also updates the task in the task set if it exists there.
  static void updateCurrentTask(Task updatedTask) {
    print('Task: Updating current task in cache...');
    print('Task: Current task ID: ${_currentTask?.id}');
    print('Task: Updated task ID: ${updatedTask.id}');

    // Update in task set if it exists
    if (_currentTaskSet != null) {
      final index = _currentTaskSet!.indexWhere((t) => t.id == updatedTask.id);
      if (index != -1) {
        print('Task: Updating task in task set at index $index');
        _currentTaskSet![index] = updatedTask;
        // Resort the cache after modification
        sortTaskSet(_currentTaskSet!);
      }
    }

    // Update current task if it matches
    if (_currentTask?.id == updatedTask.id) {
      print('Task: Updating current task reference');
      _currentTask = updatedTask;
    }
  }

  /// Updates the current context and fetches tasks for the given category and user.
  /// Returns the task set if successful, null if no tasks are found.
  static Future<List<Task>?> loadTaskSet(
      Category category, String userId) async {
    try {
      print('Loading task set for category ${category.id} and user $userId');

      // Update current context
      _currentCategory = category;
      _currentUserId = userId;
      _currentTask = null; // Clear current task when changing context

      // Query tasks from the database
      final response =
          await ApiClient.getTasksByCategoryAndUser(category.id, userId);

      print(
          'Task response fields: ${response.isNotEmpty ? 'Tasks found' : 'No tasks found'}');

      if (response.isEmpty) {
        print('No tasks found for category ${category.id}');
        _currentTaskSet = null;
        return null;
      }

      // Convert to Task objects and update cache
      _currentTaskSet = (response as List)
          .map((json) => Task.fromJson(json as Map<String, dynamic>))
          .toList();
      // Sort: unfinished first, then by suggestibleAt ascending
      sortTaskSet(_currentTaskSet!);

      print('Loaded ${_currentTaskSet!.length} tasks into cache');

      // Process links for all tasks in the set
      print('Processing links for all tasks in set');
      for (final task in _currentTaskSet!) {
        if (task.links != null && task.links!.isNotEmpty) {
          print('Processing links for task: ${task.headline}');
          await task.ensureLinksProcessed();
        }
      }

      return _currentTaskSet;
    } catch (e, stackTrace) {
      print('Error loading task set: $e');
      print('Stack trace: $stackTrace');
      clearCache(); // Clear cache on error
      rethrow;
    }
  }

  /// Fetches a random unfinished task for the given category and user.
  /// Uses cached task set if available and context matches.
  /// Returns null if no tasks are found.
  static Future<Task?> nextTask(Category category, String userId) async {
    try {
      // Check if we need to load a new task set
      if (_currentTaskSet == null ||
          _currentCategory?.id != category.id ||
          _currentUserId != userId) {
        await loadTaskSet(category, userId);
      }

      if (_currentTaskSet == null || _currentTaskSet!.isEmpty) {
        print('No tasks available for category \\${category.id}');
        return null;
      }

      // Count the number of unfinished tasks at the beginning of the sorted list
      int unfinishedCount = 0;
      for (final task in _currentTaskSet!) {
        if (!task.finished &&
            (task.suggestibleAt == null ||
                !task.suggestibleAt!.isAfter(DateTime.now()))) {
          unfinishedCount++;
        } else {
          break;
        }
      }
      if (unfinishedCount == 0) {
        print('No unfinished tasks available for category ${category.id}');
        return null;
      }
      // Select a random unfinished task from the first unfinishedCount tasks
      final random = Random();
      _currentTask = _currentTaskSet![random.nextInt(unfinishedCount)];
      print('Selected random task: \\${_currentTask!.headline}');

      // Process links for the selected task
      print('Processing links for selected task: ${_currentTask!.headline}');
      await _currentTask!.ensureLinksProcessed();

      // Update only the suggestible_at field in the database for the selected task
      await ApiClient.updateTaskSuggestibleAt(
          _currentTask!.id, _currentTask!.suggestibleAt?.toIso8601String());
      return _currentTask;
    } catch (e, stackTrace) {
      print('Error loading random task: $e');
      print('Stack trace: $stackTrace');
      rethrow;
    }
  }

  /// Marks the current task as finished in both the database and cache.
  static Future<void> finishCurrentTask() async {
    final currentTask = _currentTask;
    final currentUserId = _currentUserId;

    if (currentTask == null || currentUserId == null) {
      print('[finishCurrentTask] No current task or user ID');
      throw Exception('No current task to finish');
    }

    try {
      print(
          '[finishCurrentTask] Attempting to update task id: \\${currentTask.id}, owner_id: \\$currentUserId');
      // Update in database
      await ApiClient.updateTaskFinished(currentTask.id, true);

      // Update cache
      final updatedTask = currentTask.copyWith(finished: true, dirty: false);

      // Update the task in the cache
      if (_currentTaskSet != null) {
        final index =
            _currentTaskSet!.indexWhere((t) => t.id == currentTask.id);
        if (index != -1) {
          _currentTaskSet![index] = updatedTask;
        }
        // Resort the cache after modification
        sortTaskSet(_currentTaskSet!);
      }
      _currentTask = updatedTask;

      print('[finishCurrentTask] Task marked as finished and cache updated');
    } catch (e, stackTrace) {
      print('[finishCurrentTask] Error finishing task: \\${e.toString()}');
      print('[finishCurrentTask] Stack trace: \\${stackTrace.toString()}');
      rethrow;
    }
  }

  /// Rejects the current task by deferring it to a later time.
  /// If the task has no deferral set, initializes it to 60 minutes.
  /// Doubles the deferral time for next time.
  /// Updates both the database and cache.
  static Future<void> rejectCurrentTask() async {
    final currentTask = _currentTask;
    final currentUserId = _currentUserId;

    print("Rejecting task ${currentTask?.headline}");
    if (currentTask == null || currentUserId == null) {
      throw Exception('No current task to reject');
    }

    try {
      // Calculate new deferral time (default to 60 minutes if not set)
      final currentDeferral = currentTask.deferral ?? 60;
      final newDeferral = currentDeferral * 2;

      // Calculate new suggestible time
      final now = DateTime.now();
      final newSuggestibleAt = now.add(Duration(minutes: currentDeferral));

      // Update in database
      await ApiClient.updateTaskSuggestibleAt(
          currentTask.id, newSuggestibleAt.toIso8601String());
      await ApiClient.updateTaskDeferral(currentTask.id, newDeferral);

      // Update cache
      final updatedTask = currentTask.copyWith(
          suggestibleAt: newSuggestibleAt, deferral: newDeferral, dirty: false);

      // Update the task in the cache
      if (_currentTaskSet != null) {
        final index =
            _currentTaskSet!.indexWhere((t) => t.id == currentTask.id);
        if (index != -1) {
          print("Updating task \\${updatedTask.headline} in cache");
          _currentTaskSet![index] = updatedTask;
        }
        // Resort the cache after modification
        sortTaskSet(_currentTaskSet!);
      }
      _currentTask = updatedTask;

      print(
          'Task deferred to ${newSuggestibleAt.toLocal()} with new deferral of $newDeferral minutes');
    } catch (e, stackTrace) {
      print('Error rejecting task: $e');
      print('Stack trace: $stackTrace');
      rethrow;
    }
  }

  static Future<Task?> loadRandomTask(Category category, String userId) async {
    try {
      print('Before nextTask:');
      print('Current task: ${currentTask?.headline}');
      print('Task set size: ${currentTaskSet?.length}');
      print('Current category: ${currentCategory?.headline}');
      print('Current user: $currentUserId');

      final task = await nextTask(category, userId);

      print('After nextTask:');
      print('Current task: ${currentTask?.headline}');
      print('Task set size: ${currentTaskSet?.length}');
      print('Current category: ${currentCategory?.headline}');
      print('Current user: $currentUserId');

      return task;
    } catch (e, stackTrace) {
      print('Error loading random task: $e');
      print('Stack trace: $stackTrace');
      rethrow;
    }
  }

  // Sorts a list of tasks: unfinished first, then by suggestibleAt ascending
  static void sortTaskSet(List<Task> tasks) {
    tasks.sort((a, b) {
      // 1. Unfinished (false) first
      if (a.finished != b.finished) {
        return a.finished ? 1 : -1;
      }
      // 2. Ascending suggestibleAt (nulls first - for immediate availability)
      if (a.suggestibleAt == null && b.suggestibleAt == null) return 0;
      if (a.suggestibleAt == null) return -1; // nulls first
      if (b.suggestibleAt == null) return 1; // nulls first
      return a.suggestibleAt!.compareTo(b.suggestibleAt!);
    });
    // Print a report of the sorted tasks
    print('[sortTaskSet] Sorted task cache:');
    for (final t in tasks) {
      final minutes = t.suggestibleAt != null
          ? t.suggestibleAt!.difference(DateTime.now()).inMinutes
          : 'n/a';
      print(
          '  headline: "${t.headline}", finished: ${t.finished}, suggestible in $minutes minutes');
    }
  }

  // Utility: Convert a string to a List<String> of URLs
  static List<String> parseLinks(String? linksString) {
    if (linksString == null || linksString.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(linksString);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    } catch (e) {
      // Fallback: try splitting by comma
      return linksString
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [];
  }

  // Utility: Convert a List<String> of URLs to a PostgreSQL array for storage
  static List<String> linksToArray(List<String>? links) {
    if (links == null || links.isEmpty) return [];
    return links; // PostgreSQL array - no JSON encoding needed
  }

  /// Returns a formatted string showing when the task will be available again.
  /// Returns null if the task is not deferred (suggestibleAt is null) or if the suggestible time is in the past.
  /// Time is expressed in the most appropriate unit:
  /// - Less than a minute: seconds
  /// - Less than an hour: minutes (and seconds if less than 5 minutes)
  /// - Less than a day: hours and minutes
  /// - Otherwise: days and hours
  String? getSuggestibleTimeDisplay() {
    if (suggestibleAt == null) return null;
    if (!suggestibleAt!.isAfter(DateTime.now().toUtc())) return null;

    final difference = suggestibleAt!.difference(DateTime.now().toUtc());
    final seconds = difference.inSeconds;
    final minutes = difference.inMinutes;
    final hours = difference.inHours;
    final days = difference.inDays;

    // Get the remainder for the next smaller unit
    final remainingSeconds = seconds % 60;
    final remainingMinutes = minutes % 60;
    final remainingHours = hours % 24;
    const preface = "Deferred for";

    if (seconds < 60) {
      return '$preface $seconds second${seconds == 1 ? '' : 's'}';
    } else if (minutes < 60) {
      if (minutes < 5) {
        // For times less than 5 minutes, show seconds too
        return '$preface $minutes minute${minutes == 1 ? '' : 's'} and $remainingSeconds second${remainingSeconds == 1 ? '' : 's'}';
      }
      return '$preface $minutes minute${minutes == 1 ? '' : 's'}';
    } else if (hours < 24) {
      return '$preface $hours hour${hours == 1 ? '' : 's'} and $remainingMinutes minute${remainingMinutes == 1 ? '' : 's'}';
    } else {
      return '$preface $days day${days == 1 ? '' : 's'} and $remainingHours hour${remainingHours == 1 ? '' : 's'}';
    }
  }

  // Update ensureLinksProcessed to only handle display processing
  Future<void> ensureLinksProcessed() async {
    // If links are already processed or there are no links, return immediately
    if (links == null ||
        (processedLinks != null && processedLinks!.length == links!.length)) {
      return;
    }

    print('Processing links for display: $headline');
    print('Raw URLs: $links');

    // Process links for display only
    final processed = await LinkProcessor.processLinksForDisplay(links!);
    processedLinks = processed;

    print(
        'Processed links for display: ${processed.map((p) => p.originalLink).toList()}');
  }

  // Add a method to validate links before saving
  static List<String> validateLinks(List<String> links) {
    return links.where((link) => LinkProcessor.isValidUrl(link)).toList();
  }

  /// Extracts URL from HTML link string
  static String? _extractUrlFromHtmlLink(String htmlLink) {
    if (htmlLink.startsWith('<a href="') && htmlLink.contains('">')) {
      final startIndex = htmlLink.indexOf('href="') + 6;
      final endIndex = htmlLink.indexOf('">', startIndex);
      if (endIndex > startIndex) {
        return htmlLink.substring(startIndex, endIndex);
      }
    }
    // If it's not an HTML link, return as is (might be a plain URL)
    if (htmlLink.startsWith('http')) {
      return htmlLink;
    }
    return null;
  }

  /// Checks if a link already exists in this task.
  /// Returns true if the link is already present, false otherwise.
  /// This method handles both HTML links and plain URLs.
  bool hasLink(String link) {
    print('Task.hasLink: Checking if task "$headline" has link: $link');
    print('Task.hasLink: Task links: $links');

    // Extract URL from the link to check
    final linkUrl = _extractUrlFromHtmlLink(link);
    if (linkUrl == null) {
      print('Task.hasLink: Could not extract URL from link');
      return false;
    }

    print('Task.hasLink: Extracted URL: $linkUrl');

    // Check if the task already has this link
    if (links != null) {
      for (final existingLink in links!) {
        print('Task.hasLink: Checking existing link: $existingLink');
        final existingUrl = _extractUrlFromHtmlLink(existingLink);
        print('Task.hasLink: Extracted existing URL: $existingUrl');
        if (existingUrl != null && existingUrl == linkUrl) {
          print('Task.hasLink: Link found in task: $linkUrl');
          return true;
        }
      }
    } else {
      print('Task.hasLink: Task has no links');
    }

    print('Task.hasLink: Link not found in task: $linkUrl');
    return false;
  }

  /// Ensures a link is added to the task only if it isn't already in the array.
  /// Returns an error message if the link was redundant, null if the link was added successfully.
  /// This method handles both HTML links and plain URLs.
  String? ensureLink(String newLink) {
    print('Task.ensureLink: Checking link: $newLink');

    // First check if the task already has this link
    if (hasLink(newLink)) {
      print('Task.ensureLink: Link already exists in task');
      return 'This link is already in the task';
    }

    // Extract URL from the new link for validation
    final newUrl = _extractUrlFromHtmlLink(newLink);
    if (newUrl == null) {
      print('Task.ensureLink: Could not extract URL from link');
      return 'Invalid link format';
    }

    print('Task.ensureLink: Extracted URL: $newUrl');

    // Add the link if no duplicate found
    print('Task.ensureLink: Adding new link: $newLink');
    final updatedLinks = List<String>.from(links ?? []);
    updatedLinks.add(newLink);

    // Update the links field (this creates a new Task instance)
    // Note: This method doesn't modify the current instance, it returns the result
    // The caller should handle the actual update
    return null; // No error, link was added successfully
  }

  /// Checks if a link already exists in any task in the current category.
  /// Returns an error message if the link exists in another task, null if it's unique.
  static Future<String?> checkForDuplicateLinkInCategory(
      String htmlLink, int categoryId, String userId) async {
    print('Task.checkForDuplicateLinkInCategory: Checking link: $htmlLink');

    final extractedUrl = _extractUrlFromHtmlLink(htmlLink);
    if (extractedUrl == null) {
      print(
          'Task.checkForDuplicateLinkInCategory: Could not extract URL from link');
      return 'Invalid link format';
    }

    print(
        'Task.checkForDuplicateLinkInCategory: Checking for URL: $extractedUrl');

    // Get existing tasks for the current category
    final existingTasks =
        await ApiClient.getTasksByCategoryAndUser(categoryId, userId);

    print(
        'Task.checkForDuplicateLinkInCategory: Checking against ${existingTasks.length} existing tasks');

    for (final task in existingTasks) {
      if (task.links != null && task.links!.isNotEmpty) {
        for (final existingLink in task.links!) {
          final existingUrl = _extractUrlFromHtmlLink(existingLink);
          if (existingUrl != null && existingUrl == extractedUrl) {
            print(
                'Task.checkForDuplicateLinkInCategory: Found duplicate link in task "${task.headline}" (ID: ${task.id})');
            return 'This link already exists in task "${task.headline}"';
          }
        }
      }
    }

    print('Task.checkForDuplicateLinkInCategory: No duplicate link found');
    return null; // No duplicate found
  }

  /// Revives a task by setting its suggestibleAt time to now.
  /// Updates both the database and cache.
  static Future<void> reviveTask(Task task, String userId) async {
    try {
      print('Task.reviveTask() called for task: ${task.headline}');
      final now = DateTime.now();

      // Update in database
      print('Task.reviveTask(): Updating database for task ${task.id}');
      await ApiClient.updateTaskSuggestibleAt(task.id, now.toIso8601String());
      print('Task.reviveTask(): Database update completed');

      // Update cache
      final updatedTask = task.copyWith(suggestibleAt: now, dirty: false);

      // Update the task in the cache
      if (_currentTaskSet != null) {
        final index = _currentTaskSet!.indexWhere((t) => t.id == task.id);
        if (index != -1) {
          _currentTaskSet![index] = updatedTask;
          print('Task.reviveTask(): Updated task in _currentTaskSet cache');
        }
        // Resort the cache after modification
        sortTaskSet(_currentTaskSet!);
      }
      if (_currentTask?.id == task.id) {
        _currentTask = updatedTask;
        print('Task.reviveTask(): Updated _currentTask cache');
      }

      print('Task ${task.headline} revived at ${now.toLocal()}');
    } catch (e, stackTrace) {
      print('Error reviving task: $e');
      print('Stack trace: $stackTrace');
      rethrow;
    }
  }

  /// Evaluates whether this task is currently suggestible.
  /// A task is suggestible if:
  /// 1. It is not finished
  /// 2. It has no suggestibleAt time set, OR the suggestibleAt time has passed
  ///
  /// This method handles timezone conversion from UTC to local time for consistent comparison.
  bool get isSuggestible {
    if (finished) return false;

    if (suggestibleAt == null) return true;

    // Compare UTC times directly to avoid timezone conversion issues
    final now = DateTime.now().toUtc();

    // Compare UTC times to avoid timezone issues

    return !suggestibleAt!.isAfter(now);
  }

  /// Evaluates whether this task is currently deferred (not suggestible).
  /// A task is deferred if it has a suggestibleAt time that is in the future.
  ///
  /// This method handles timezone conversion from UTC to local time for consistent comparison.
  bool get isDeferred {
    if (finished) return false;

    if (suggestibleAt == null) return false;

    // Compare UTC times directly to avoid timezone conversion issues
    final now = DateTime.now().toUtc();

    return suggestibleAt!.isAfter(now);
  }

  /// Reset all guest tasks to their initial state.
  /// This method is called when guest mode is requested to ensure a fresh start.
  /// Updates all tasks owned by the guest user to have:
  /// - suggestible_at: null (immediately suggestible)
  /// - deferral: null (reset deferral counter)
  /// - finished: false (mark as unfinished)
  static Future<void> resetGuestTasks() async {
    try {
      print('Task.resetGuestTasks(): Resetting guest tasks...');

      // Use the centralized guest user ID
      const guestUserId = GuestUserManager.guestUserId;

      // Update all tasks owned by the guest user
      await ApiClient.updateGuestTasks(guestUserId);

      print('Task.resetGuestTasks(): Guest tasks reset successfully');

      // Clear the cache since we've modified the database
      clearCache();
      print('Task.resetGuestTasks(): Cache cleared after reset');
    } catch (e) {
      print('Task.resetGuestTasks(): Error resetting guest tasks: $e');
      // Don't throw the error - we still want to proceed with guest mode
      // even if the reset fails
    }
  }
}
