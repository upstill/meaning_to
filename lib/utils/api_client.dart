import 'package:meaning_to/utils/auth.dart';
import 'package:meaning_to/models/task.dart';
import 'package:meaning_to/models/category.dart';
import 'package:meaning_to/utils/pending_channel_store.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ApiClient {
  // Temporary: Use Supabase directly for testing
  static SupabaseClient get _supabase => Supabase.instance.client;

  // Task operations
  static Future<List<Task>> getTasks() async {
    try {
      // Temporary: Use Supabase directly
      final userId = AuthUtils.getCurrentUserId();
      final isGuest = AuthUtils.isGuestUser();

      print('Getting tasks for user: $userId (guest: $isGuest)');

      final response =
          await _supabase.from('Tasks').select('*').eq('owner_id', userId);

      return (response as List)
          .map((taskData) => Task.fromJson(taskData))
          .toList();
    } catch (e) {
      print('Error getting tasks from Supabase: $e');
      rethrow;
    }
  }

  static Future<Task?> getTask(String taskId) async {
    try {
      // Temporary: Use Supabase directly
      final response =
          await _supabase.from('Tasks').select('*').eq('id', taskId).single();

      return Task.fromJson(response);
    } catch (e) {
      // Task not found
      return null;
    }
  }

  /// Search tasks by headline using Postgres ILIKE for case-insensitive partial matching
  /// Returns all tasks where the headline contains the search query (case-insensitive)
  static Future<List<Task>> searchTasksByHeadline(String searchQuery) async {
    try {
      final userId = AuthUtils.getCurrentUserId();

      // Escape special ILIKE characters (% and _) in the user's query
      // These are wildcards in ILIKE, so we need to escape them to treat them as literals
      final escapedQuery = searchQuery
          .replaceAll('\\', '\\\\') // Escape backslashes first
          .replaceAll('%', '\\%') // Escape percent signs
          .replaceAll('_', '\\_'); // Escape underscores

      // Use ILIKE with wildcard pattern for partial matching
      // %query% means "contains query" (case-insensitive)
      final pattern = '%$escapedQuery%';

      final response = await _supabase
          .from('Tasks')
          .select('*')
          .eq('owner_id', userId)
          .ilike('headline', pattern)
          .order('created_at', ascending: false);

      return (response as List)
          .map((taskData) => Task.fromJson(taskData))
          .toList();
    } catch (e) {
      print('Error searching tasks by headline: $e');
      rethrow;
    }
  }

  static Future<Task> updateTask(
      String taskId, Map<String, dynamic> updates) async {
    try {
      // Temporary: Use Supabase directly
      // Parse taskId to int for proper database comparison
      final taskIdInt = int.parse(taskId);
      final response = await _supabase
          .from('Tasks')
          .update(updates)
          .eq('id', taskIdInt)
          .select()
          .single();

      return Task.fromJson(response);
    } catch (e) {
      print('Error updating task in Supabase: $e');
      rethrow;
    }
  }

  static Future<Task> createTask(Map<String, dynamic> taskData) async {
    try {
      // Temporary: Use Supabase directly
      final response =
          await _supabase.from('Tasks').insert(taskData).select().single();

      return Task.fromJson(response);
    } catch (e) {
      print('Error creating task in Supabase: $e');
      rethrow;
    }
  }

  static Future<Task?> deleteTask(String taskId) async {
    try {
      // Temporary: Use Supabase directly
      final response =
          await _supabase.from('Tasks').delete().eq('id', taskId).select();

      if ((response as List).isEmpty) {
        print('No task found to delete with ID: $taskId');
        return null;
      }

      final taskData = (response as List).first;
      return Task.fromJson(taskData);
    } catch (e) {
      print('Error deleting task in Supabase: $e');
      rethrow;
    }
  }

  // Additional task operations needed by Task model
  static Future<void> updateTaskSuggestibleAt(
      int taskId, String? suggestibleAt) async {
    try {
      await _supabase.from('Tasks').update(
          {'suggestible_at': suggestibleAt}).eq('id', taskId.toString());
    } catch (e) {
      print('Error updating task suggestible_at in Supabase: $e');
      rethrow;
    }
  }

  static Future<void> updateTaskFinished(int taskId, bool finished) async {
    try {
      await _supabase
          .from('Tasks')
          .update({'finished': finished}).eq('id', taskId.toString());
    } catch (e) {
      print('Error updating task finished in Supabase: $e');
      rethrow;
    }
  }

  static Future<void> updateTaskDeferral(int taskId, int? deferral) async {
    try {
      await _supabase
          .from('Tasks')
          .update({'deferral': deferral}).eq('id', taskId.toString());
    } catch (e) {
      print('Error updating task deferral in Supabase: $e');
      rethrow;
    }
  }

  /// Set a task's priority (0–5); optionally also reset/set its hit count.
  static Future<void> updateTaskPriority(int taskId, int priority,
      {int? hitCount}) async {
    try {
      await _supabase.from('Tasks').update({
        'priority': priority,
        if (hitCount != null) 'hit_count': hitCount,
      }).eq('id', taskId);
    } catch (e) {
      print('Error updating task priority in Supabase: $e');
      rethrow;
    }
  }

  static Future<void> updateTaskHitCount(int taskId, int hitCount) async {
    try {
      await _supabase
          .from('Tasks')
          .update({'hit_count': hitCount}).eq('id', taskId);
    } catch (e) {
      print('Error updating task hit_count in Supabase: $e');
      rethrow;
    }
  }

  static Future<void> updateTaskShared(int taskId, bool shared) async {
    try {
      await _supabase
          .from('Tasks')
          .update({'shared': shared}).eq('id', taskId.toString());
    } catch (e) {
      print('Error updating task shared in Supabase: $e');
      rethrow;
    }
  }

  static Future<List<Task>> getTasksByCategoryAndUser(
      int categoryId, String userId) async {
    try {
      final response = await _supabase
          .from('Tasks')
          .select(
              'id,headline,notes,synopsis,category_id,owner_id,finished,shared,links,original_id,suggestible_at,created_at,priority,hit_count')
          .eq('category_id', categoryId)
          .eq('owner_id', userId)
          .order('suggestible_at', ascending: true)
          .order('created_at', ascending: false);

      return (response as List)
          .map((taskData) => Task.fromJson(taskData))
          .toList();
    } catch (e) {
      print('Error getting tasks by category and user in Supabase: $e');
      rethrow;
    }
  }

  /// Load tasks for a shared category (no owner_id filter — RLS grants access)
  static Future<List<Task>> getTasksByCategory(int categoryId) async {
    try {
      final response = await _supabase
          .from('Tasks')
          .select(
              'id,headline,notes,synopsis,category_id,owner_id,finished,shared,links,original_id,suggestible_at,created_at,priority,hit_count')
          .eq('category_id', categoryId)
          .order('suggestible_at', ascending: true)
          .order('created_at', ascending: false);

      return (response as List)
          .map((taskData) => Task.fromJson(taskData))
          .toList();
    } catch (e) {
      print('Error getting tasks by category in Supabase: $e');
      rethrow;
    }
  }

  static Future<void> updateGuestTasks(String guestUserId) async {
    try {
      print(
          'updateGuestTasks: Resetting all tasks for guest user: $guestUserId');

      // Reset all guest tasks to their initial state:
      // - suggestible_at: null (immediately suggestible)
      // - deferral: null (reset deferral counter)
      // - finished: false (mark as unfinished)
      await _supabase.from('Tasks').update({
        'suggestible_at': null,
        'deferral': null,
        'finished': false,
      }).eq('owner_id', guestUserId);

      print('updateGuestTasks: Successfully reset $guestUserId tasks');
    } catch (e) {
      print('Error updating guest tasks in Supabase: $e');
      rethrow;
    }
  }

  // Category operations
  static Future<List<Category>> getCategories() async {
    try {
      // Temporary: Use Supabase directly
      final userId = AuthUtils.getCurrentUserId();
      final isGuest = AuthUtils.isGuestUser();

      print('Getting categories for user: $userId (guest: $isGuest)');
      print('User ID type: ${userId.runtimeType}');
      print('User ID length: ${userId.length}');

      // Check if Supabase client is working
      print('Supabase client initialized: true');

      // Get all categories and filter in Dart
      print('Getting all categories and filtering in Dart...');
      final allCategories = await _supabase.from('Categories').select('*');
      print('All categories in database: ${allCategories.length}');

      // Show all categories and their owner IDs
      print('All categories with owner IDs:');
      for (var category in allCategories) {
        print('- ${category['headline']} (owner: ${category['owner_id']})');
      }

      // Filter in Dart instead of database
      final filteredCategories = allCategories.where((category) {
        final ownerId = category['owner_id'] as String;
        final matches = ownerId == userId;
        print('Comparing $ownerId == $userId: $matches');
        return matches;
      }).toList();

      print('Filtered categories: ${filteredCategories.length}');

      for (var category in filteredCategories) {
        print(
            '- ${category['headline']} (ID: ${category['id']}, owner: ${category['owner_id']})');
      }

      // Convert to Category objects first
      final categories = filteredCategories
          .map((categoryData) => Category.fromJson(categoryData))
          .toList();

      // Sort by last_access, most recent first
      categories.sort((a, b) {
        // Handle null last_access values (put them at the end)
        if (a.lastAccess == null && b.lastAccess == null) return 0;
        if (a.lastAccess == null) return 1;
        if (b.lastAccess == null) return -1;

        // Sort by last_access in descending order (most recent first)
        return b.lastAccess!.compareTo(a.lastAccess!);
      });

      // Fetch shared categories (subscribed by this user but owned by others)
      if (!isGuest) {
        try {
          final sharedRows = await _supabase
              .from('shared_categories')
              .select('category_id, owner_name, available, Categories(*)')
              .eq('user_id', userId);

          final sharedCategories = (sharedRows as List).map((row) {
            final cat = Category.fromJson(
                row['Categories'] as Map<String, dynamic>);
            return cat.copyWithShared(
              isShared: true,
              ownerName: row['owner_name'] as String,
              isAvailable: row['available'] as bool? ?? true,
            );
          }).toList();

          // Interleave: each shared category goes right after its owned counterpart.
          // Walk the owned list; after each owned entry, append any shared
          // entry with the same id. Orphaned shared categories go at the end.
          // Only surface available shared categories on the home screen.
          // Unavailable ones remain in shared_categories (visible in My Shares)
          // but should not appear in the main pursuit list.
          final availableShared =
              sharedCategories.where((c) => c.isAvailable).toList();

          final ownedIds = {for (final c in categories) c.id};
          final result = <Category>[];
          for (final owned in categories) {
            result.add(owned);
            for (final shared in availableShared) {
              if (shared.id == owned.id) result.add(shared);
            }
          }
          for (final shared in availableShared) {
            if (!ownedIds.contains(shared.id)) result.add(shared);
          }
          return result;
        } catch (e) {
          print('Error fetching shared categories: $e');
          // Fall through and return just owned categories
        }
      }

      return categories;
    } catch (e) {
      print('Error getting categories from Supabase: $e');
      print('Error type: ${e.runtimeType}');
      rethrow;
    }
  }

  static Future<Category> createCategory(
      Map<String, dynamic> categoryData) async {
    try {
      // Temporary: Use Supabase directly
      final response = await _supabase
          .from('Categories')
          .insert(categoryData)
          .select()
          .single();

      return Category.fromJson(response);
    } catch (e) {
      print('Error creating category in Supabase: $e');
      rethrow;
    }
  }

  static Future<Category> deleteCategory(String categoryId) async {
    try {
      // Temporary: Use Supabase directly
      final response = await _supabase
          .from('Categories')
          .delete()
          .eq('id', categoryId)
          .select()
          .single();

      return Category.fromJson(response);
    } catch (e) {
      print('Error deleting category in Supabase: $e');
      rethrow;
    }
  }

  static Future<Category> updateCategory(
      String categoryId, Map<String, dynamic> updates) async {
    try {
      // Temporary: Use Supabase directly
      final response = await _supabase
          .from('Categories')
          .update(updates)
          .eq('id', categoryId)
          .select()
          .single();

      return Category.fromJson(response);
    } catch (e) {
      print('Error updating category in Supabase: $e');
      rethrow;
    }
  }

  static Future<Category?> getCategoryById(int categoryId) async {
    try {
      // Temporary: Use Supabase directly
      final response = await _supabase
          .from('Categories')
          .select('*')
          .eq('id', categoryId)
          .single();

      return Category.fromJson(response);
    } catch (e) {
      // Category not found or other error
      print('Error fetching category by ID: $e');
      return null;
    }
  }

  static Future<String?> getCategoryHeadlineById(int categoryId) async {
    try {
      // Only fetch the headline column
      final response = await _supabase
          .from('Categories')
          .select('headline')
          .eq('id', categoryId)
          .single();

      return response['headline'] as String?;
    } catch (e) {
      // Category not found or other error
      print('Error fetching category headline by ID: $e');
      return null;
    }
  }

  /// Find duplicate task by headline or links
  /// Only searches within categories owned by the user that match specified original_ids
  /// Uses Postgres function for efficient filtering, then precise matching in Dart
  static Future<Task?> findDuplicateTask({
    required String userId,
    required String headline,
    List<String>? links,
    required List<int> categoryOriginalIds,
  }) async {
    try {
      print('ApiClient.findDuplicateTask:');
      print('  userId: $userId');
      print('  headline: "$headline"');
      print('  links: $links');
      print('  categoryOriginalIds: $categoryOriginalIds');

      List<Task> candidates = [];

      // Try to call the Postgres function first
      try {
        print('  Attempting to call Postgres function...');
        final response = await _supabase.rpc(
          'find_duplicate_tasks_by_link_or_headline',
          params: {
            'p_user_id': userId,
            'p_headline': headline,
            'p_links': links,
            'p_category_original_ids': categoryOriginalIds,
          },
        );

        if (response != null && (response as List).isNotEmpty) {
          candidates = (response)
              .map((data) => Task.fromJson(data as Map<String, dynamic>))
              .toList();
          print(
              '  ✓ Postgres function returned ${candidates.length} candidate(s)');
        } else {
          print('  Postgres function returned no candidates');
        }
      } catch (rpcError) {
        print('  ⚠ Postgres function call failed: $rpcError');
        print('  Falling back to join-based query...');

        // Fallback: Use join-based query
        final response = await _supabase
            .from('Tasks')
            .select('*, Categories!inner(id, owner_id, original_id)')
            .eq('Categories.owner_id', userId)
            .inFilter('Categories.original_id', categoryOriginalIds)
            .ilike('headline', headline.trim());

        if (response.isNotEmpty) {
          candidates = response.map((data) {
            final taskData = Map<String, dynamic>.from(data);
            taskData.remove('Categories');
            return Task.fromJson(taskData);
          }).toList();
          print('  ✓ Join query returned ${candidates.length} candidate(s)');
        }

        // If no headline match and we have links, search by links
        if (candidates.isEmpty && links != null && links.isNotEmpty) {
          print('  Searching by links...');
          final tasksResponse = await _supabase
              .from('Tasks')
              .select('*, Categories!inner(id, owner_id, original_id)')
              .eq('Categories.owner_id', userId)
              .inFilter('Categories.original_id', categoryOriginalIds)
              .not('links', 'is', null);

          final allTasks = (tasksResponse as List);
          print('  Checking ${allTasks.length} tasks with links');

          final searchUrls = links
              .map((link) => _extractUrlFromLink(link)?.toLowerCase())
              .where((url) => url != null)
              .toSet();

          for (final taskData in allTasks) {
            final taskLinks = taskData['links'] as List<dynamic>?;
            if (taskLinks != null) {
              for (final taskLink in taskLinks) {
                final taskUrl =
                    _extractUrlFromLink(taskLink.toString())?.toLowerCase();
                if (taskUrl != null && searchUrls.contains(taskUrl)) {
                  final cleanTaskData = Map<String, dynamic>.from(taskData);
                  cleanTaskData.remove('Categories');
                  candidates.add(Task.fromJson(cleanTaskData));
                  break;
                }
              }
            }
          }
          print('  Found ${candidates.length} link-matching candidates');
        }
      }

      if (candidates.isEmpty) {
        print('  No duplicate candidates found');
        return null;
      }

      // Now do precise matching in Dart to find the best match
      // Priority 1: Exact headline match
      for (final candidate in candidates) {
        if (candidate.headline.toLowerCase().trim() ==
            headline.toLowerCase().trim()) {
          print('  ✓ Found exact headline match: "${candidate.headline}"');
          return candidate;
        }
      }

      // Priority 2: URL match with extracted URL comparison
      if (links != null && links.isNotEmpty) {
        final searchUrls = links
            .map((link) => _extractUrlFromLink(link)?.toLowerCase())
            .where((url) => url != null)
            .toSet();

        print('  Extracted ${searchUrls.length} search URLs for matching');

        for (final candidate in candidates) {
          if (candidate.links != null) {
            for (final candidateLink in candidate.links!) {
              final candidateUrl =
                  _extractUrlFromLink(candidateLink)?.toLowerCase();
              if (candidateUrl != null && searchUrls.contains(candidateUrl)) {
                print('  ✓ Found URL match: "${candidate.headline}"');
                print('    Matching URL: $candidateUrl');
                return candidate;
              }
            }
          }
        }
      }

      print('  No precise match found among candidates');
      return null;
    } catch (e) {
      print('Error finding duplicate task: $e');
      print('Error details: ${e.runtimeType}');
      return null;
    }
  }

  /// Extract URL from HTML link or return plain URL
  static String? _extractUrlFromLink(String linkText) {
    // If it's already a plain URL, return it
    if (linkText.startsWith('http://') || linkText.startsWith('https://')) {
      return linkText;
    }

    // Otherwise, try to extract from HTML format
    final regex = RegExp(r'href=["\x27]([^"\x27]+)["\x27]');
    final match = regex.firstMatch(linkText);
    return match?.group(1);
  }

  // ── Sharing ────────────────────────────────────────────────────────────────
  // Legacy single-category invitations (share_invitations / redeem_invitation)
  // are retained only so links issued before the 2026-06-29 unified-share-link
  // overhaul still redeem. New sharing uses create_share_link / redeem_share_link
  // further below.

  /// Redeems a legacy share invitation token and returns the subscribed
  /// category ID.
  static Future<int> redeemInvitation(String token) async {
    print('[redeemInvitation] calling RPC redeem_invitation, token length=${token.length}');
    try {
      final response = await _supabase.rpc(
        'redeem_invitation',
        params: {'p_token': token},
      );
      print('[redeemInvitation] RPC raw response: $response (type: ${response.runtimeType})');
      return response as int;
    } catch (e, stack) {
      print('[redeemInvitation] ERROR: $e');
      print('[redeemInvitation] Stack: $stack');
      rethrow;
    }
  }

  /// Returns invitation details for a given token, or null if not found.
  /// Uses the get_invitation_info RPC (SECURITY DEFINER) so any authenticated
  /// user can inspect a token regardless of who created the invitation.
  static Future<({int? categoryId, bool openToAll})?>
      getInvitationDetails(String token) async {
    try {
      final rows = await _supabase.rpc(
        'get_invitation_info',
        params: {'p_token': token},
      );
      print('[getInvitationDetails] RPC response: $rows');
      if ((rows as List).isNotEmpty) {
        final row = rows.first as Map<String, dynamic>;
        return (
          categoryId: row['category_id'] as int?,
          openToAll: row['open_to_all'] as bool? ?? false,
        );
      }
      return null;
    } catch (e) {
      print('[getInvitationDetails] ERROR: $e');
      return null;
    }
  }

  /// Removes a shared category subscription for the current user.
  static Future<void> releaseSharedCategory(int categoryId) async {
    try {
      await _supabase
          .from('shared_categories')
          .delete()
          .eq('category_id', categoryId);
    } catch (e) {
      print('Error releasing shared category: $e');
      rethrow;
    }
  }

  /// Returns ALL categories shared with the current user (including unavailable),
  /// for use in My Shares where the full list is needed.
  static Future<List<Category>> getAllSharedWithMe() async {
    final userId = AuthUtils.getCurrentUserId();
    if (userId == null) return [];
    try {
      final rows = await _supabase
          .from('shared_categories')
          .select('category_id, owner_name, available, shared_at, Categories(*)')
          .eq('user_id', userId)
          .order('shared_at', ascending: false); // newest first
      return (rows as List).map((row) {
        final cat =
            Category.fromJson(row['Categories'] as Map<String, dynamic>);
        return cat.copyWithShared(
          isShared: true,
          ownerName: row['owner_name'] as String,
          isAvailable: row['available'] as bool? ?? true,
        );
      }).toList();
    } catch (e) {
      print('Error fetching shared-with-me categories: $e');
      return [];
    }
  }

  /// Toggles whether a shared category subscription appears on the home screen.
  static Future<void> setSharedCategoryAvailable(
      int categoryId, bool available) async {
    try {
      final userId = AuthUtils.getCurrentUserId();
      await _supabase
          .from('shared_categories')
          .update({'available': available})
          .eq('category_id', categoryId)
          .eq('user_id', userId);
    } catch (e) {
      print('Error updating shared category availability: $e');
      rethrow;
    }
  }

  /// Subscribes the current user to all open-to-all categories owned by
  /// [ownerEmail]. If [available] is true they appear on the home screen
  /// immediately; if false they are hidden in My Shares only.
  /// Returns the number of new subscriptions created.
  static Future<int> redeemSampleShares({bool available = true}) async {
    try {
      final response = await _supabase.rpc(
        'redeem_sample_shares',
        params: {
          'p_owner_email': 'supstill@mac.com',
          'p_available': available,
        },
      );
      return response as int;
    } catch (e) {
      print('Error redeeming sample shares: $e');
      return 0;
    }
  }

  // ── Unified share links ─────────────────────────────────────────────────────

  /// Searches other users by name or email substring, returning id + display
  /// name only (never email). Empty list for queries shorter than 2 chars.
  /// Searches the people who have granted the current user a direct-send channel
  /// (their recipients), by name. An empty/short query returns the full recipient
  /// list, so this doubles as the "who can I send to" picker. No longer searches
  /// all users or by email — there is no stranger discovery.
  static Future<List<({String id, String name})>> searchUsers(
      String query) async {
    try {
      final rows = await _supabase.rpc(
        'search_users',
        params: {'p_query': query.trim()},
      );
      return (rows as List).map((r) {
        final m = r as Map<String, dynamic>;
        return (id: m['id'] as String, name: m['name'] as String);
      }).toList();
    } catch (e) {
      print('Error searching users: $e');
      return [];
    }
  }

  /// Grants [categoryIds] (all owned by the caller) directly to [recipientId]'s
  /// Shared With Me, flagged unseen. Returns the number of pursuits granted.
  static Future<int> sendShareToUser(
      List<int> categoryIds, String recipientId) async {
    try {
      final response = await _supabase.rpc(
        'send_share_to_user',
        params: {'p_category_ids': categoryIds, 'p_recipient': recipientId},
      );
      return response as int;
    } catch (e) {
      print('Error sending share to user: $e');
      rethrow;
    }
  }

  /// Creates a reusable share link granting [categoryIds] (all must be owned by
  /// the caller). Optionally attaches target [emails] — only a redeemer whose
  /// account email matches one of these is offered a direct-send channel to the
  /// creator (the email is a gate, never revealed and never used for delivery).
  /// Returns the link id.
  static Future<String> createShareLink(List<int> categoryIds,
      {List<String> emails = const []}) async {
    try {
      final response = await _supabase.rpc(
        'create_share_link',
        params: {'p_category_ids': categoryIds, 'p_emails': emails},
      );
      return response as String;
    } catch (e) {
      print('Error creating share link: $e');
      rethrow;
    }
  }

  /// For the share-accept dialog: the link creator, whether the link carries any
  /// invite emails, and whether the current user's account email is among them.
  /// Null when not applicable (unknown link, or the caller is the creator).
  static Future<({String creatorName, bool hasInvites, bool emailMatches})?>
      shareChannelStatus(String linkId) async {
    try {
      final rows = await _supabase
          .rpc('share_channel_status', params: {'p_link': linkId});
      final list = rows as List;
      if (list.isEmpty) return null;
      final m = list.first as Map<String, dynamic>;
      return (
        creatorName: m['creator_name'] as String,
        hasInvites: m['has_invites'] as bool,
        emailMatches: m['email_matches'] as bool,
      );
    } catch (e) {
      print('Error checking share channel status: $e');
      return null;
    }
  }

  /// Accepts a direct-send channel from the creator of [linkId] (email-gated
  /// server-side). Idempotent.
  static Future<void> acceptShareChannel(String linkId) async {
    await _supabase.rpc('accept_share_channel', params: {'p_link': linkId});
  }

  /// People who have granted the current user a direct-send channel — i.e. those
  /// the user may send Pursuits to. (For the "manage" view of my own inbound
  /// permissions, use [listAllowedSenders].)
  static Future<List<({String id, String name})>> listAllowedSenders() async {
    try {
      final rows = await _supabase.rpc('list_allowed_senders');
      return (rows as List).map((r) {
        final m = r as Map<String, dynamic>;
        return (id: m['id'] as String, name: m['name'] as String);
      }).toList();
    } catch (e) {
      print('Error listing allowed senders: $e');
      return [];
    }
  }

  /// Revoke a sender's channel (unfriend) — they can no longer send you Pursuits.
  static Future<void> revokeAllowedSender(String senderId) async {
    await _supabase
        .rpc('revoke_allowed_sender', params: {'p_sender': senderId});
  }

  /// Previews a share link (callable while logged out): the inviter's display
  /// name and how many pursuits it grants. Returns null if the link is unknown.
  static Future<({String inviterName, int numPursuits})?> getShareLinkPreview(
      String linkId) async {
    try {
      final rows = await _supabase.rpc(
        'get_share_link_preview',
        params: {'p_link': linkId},
      );
      final list = rows as List;
      if (list.isEmpty) return null;
      final m = list.first as Map<String, dynamic>;
      final name = m['inviter_name'] as String?;
      if (name == null || name.isEmpty) return null;
      return (
        inviterName: name,
        numPursuits: (m['num_pursuits'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      print('Error fetching share link preview: $e');
      return null;
    }
  }

  /// The pursuits a share link grants, for a guest read-only preview. Uses an
  /// anon RPC because RLS otherwise hides another user's categories from a
  /// guest. Each is marked shared with the owner's display name.
  static Future<List<Category>> getShareLinkPursuits(String linkId) async {
    try {
      final rows = await _supabase
          .rpc('get_share_link_pursuits', params: {'p_link': linkId});
      return (rows as List).map((r) {
        final m = r as Map<String, dynamic>;
        final cat = Category.fromJson(m['category'] as Map<String, dynamic>);
        return cat.copyWithShared(
          isShared: true,
          ownerName: (m['owner_name'] as String?) ?? 'Someone',
          // Available=true so they appear in the main list + pursuit dropdown
          // (that dropdown hides shared-but-unavailable categories).
          isAvailable: true,
        );
      }).toList();
    } catch (e) {
      print('Error fetching share link pursuits: $e');
      return [];
    }
  }

  /// The shared (non-private) tasks of one of a share link's categories, for a
  /// guest read-only preview (anon RPC, same RLS reason as above).
  static Future<List<Task>> getShareLinkTasks(
      String linkId, int categoryId) async {
    try {
      final rows = await _supabase.rpc('get_share_link_tasks',
          params: {'p_link': linkId, 'p_category': categoryId});
      return (rows as List)
          .map((t) => Task.fromJson(t as Map<String, dynamic>))
          .toList();
    } catch (e) {
      print('Error fetching share link tasks: $e');
      return [];
    }
  }

  /// Redeems a share link, subscribing the current user to every pursuit it
  /// grants. Returns each granted pursuit's id + headline (for notification).
  static Future<List<({int id, String headline})>> redeemShareLink(
      String linkId) async {
    try {
      final rows = await _supabase.rpc(
        'redeem_share_link',
        params: {'p_link': linkId},
      );
      return (rows as List).map((r) {
        final m = r as Map<String, dynamic>;
        return (
          id: (m['category_id'] as num).toInt(),
          headline: m['headline'] as String
        );
      }).toList();
    } catch (e) {
      print('Error redeeming share link: $e');
      rethrow;
    }
  }

  /// Redeems a pending stashed value: either a new share link ('share:<id>') or
  /// a legacy invitation token (raw uuid). Returns the number of pursuits granted.
  static Future<int> redeemPending(String stashed) async {
    if (stashed.startsWith('share:')) {
      final linkId = stashed.substring('share:'.length);
      final granted = await redeemShareLink(linkId);
      // Record the link so Home can offer the direct-send channel afterward,
      // regardless of which redemption path ran.
      await PendingChannelStore.set(linkId);
      return granted.length;
    }
    await redeemInvitation(stashed);
    return 1;
  }

  /// Categories shared with the current user that they haven't seen yet
  /// (seen_at IS NULL). Drives the new-shares notification + highlight.
  static Future<List<Category>> getUnseenShares() async {
    final userId = AuthUtils.getCurrentUserId();
    if (userId == null) return [];
    try {
      final rows = await _supabase
          .from('shared_categories')
          .select('category_id, owner_name, available, shared_at, Categories(*)')
          .eq('user_id', userId)
          .isFilter('seen_at', null)
          .order('shared_at', ascending: false); // newest first
      return (rows as List).map((row) {
        final cat = Category.fromJson(row['Categories'] as Map<String, dynamic>);
        return cat.copyWithShared(
          isShared: true,
          ownerName: row['owner_name'] as String,
          isAvailable: row['available'] as bool? ?? true,
        );
      }).toList();
    } catch (e) {
      print('Error fetching unseen shares: $e');
      return [];
    }
  }

  /// Marks all of the current user's unseen shares as seen.
  static Future<void> markSharesSeen() async {
    final userId = AuthUtils.getCurrentUserId();
    if (userId == null) return;
    try {
      await _supabase
          .from('shared_categories')
          .update({'seen_at': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', userId)
          .isFilter('seen_at', null);
    } catch (e) {
      print('Error marking shares seen: $e');
    }
  }

  /// Returns the current user's share links, each with the pursuits it grants
  /// and the display names of who has taken it up.
  static Future<List<({String linkId, List<Category> categories, List<String> takers})>>
      getMyShareLinks() async {
    final userId = AuthUtils.getCurrentUserId();
    if (userId == null) return [];
    try {
      final rows = await _supabase
          .from('share_links')
          .select(
              'id, created_at, share_link_categories(category_id, Categories(*))')
          .eq('created_by', userId)
          .order('created_at', ascending: false);
      // Who currently holds each link's pursuits. RLS hides other users'
      // subscriptions, so this comes from a SECURITY DEFINER function scoped to
      // the caller's own links (inferred by category overlap).
      final takersByLink = <String, List<String>>{};
      try {
        final takerRows =
            (await _supabase.rpc('get_share_link_takers') as List?) ?? [];
        for (final r in takerRows) {
          final m = r as Map<String, dynamic>;
          final lid = m['link_id'] as String;
          final name = m['taker'] as String?;
          if (name != null && name.isNotEmpty) {
            final list = takersByLink[lid] ??= <String>[];
            if (!list.contains(name)) list.add(name);
          }
        }
      } catch (e) {
        print('Error fetching share-link takers: $e');
      }
      return (rows as List).map((row) {
        final items = (row['share_link_categories'] as List?) ?? [];
        final cats = items
            .map((it) => Category.fromJson((it as Map<String, dynamic>)['Categories']
                as Map<String, dynamic>))
            .toList();
        final lid = row['id'] as String;
        return (
          linkId: lid,
          categories: cats,
          takers: takersByLink[lid] ?? <String>[],
        );
      }).toList();
    } catch (e) {
      print('Error fetching share links: $e');
      return [];
    }
  }

  /// Deletes a share link so it no longer grants access to new recipients.
  static Future<void> deleteShareLink(String linkId) async {
    try {
      await _supabase.from('share_links').delete().eq('id', linkId);
    } catch (e) {
      print('Error deleting share link: $e');
      rethrow;
    }
  }
}
