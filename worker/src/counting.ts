/**
 * Counting (#91): which linked accounts each commit in a GitHub push counts
 * for. Pure: the caller looks up the installation's accounts and the owners
 * of the push's email addresses, and passes them in with the time the
 * webhook arrived. Nothing here reads the database, a clock or the network.
 *
 * The one rule, worked out once on the server (contract/README.md,
 * "Commits"):
 *
 * - A commit counts for the linked account that authored it and for each
 *   linked account named in a `Co-authored-by` line. One that is both is
 *   its author. Only accounts whose installations include the push's
 *   installation are considered.
 * - Accounts are matched by GitHub's numeric ID wherever GitHub gives one: a
 *   no-reply address carries it, and when the commit's author is the pusher
 *   the push's `sender` does. Other addresses are compared with the
 *   accounts' keyed email hashes. Only then is a username compared with the
 *   username the account had at its last connect or refresh.
 * - A commit counts on the day GitHub received the push (`receivedAt`, which
 *   the Worker stamps). A commit already pushed (`distinct: false`) is not
 *   counted again on another branch; on the default branch it is sent again
 *   with `landedAt`, the contract's "one commit, two arrivals".
 * - Bot pushes, deleted branches, tags and pushes with no commits count
 *   nothing. Two kinds of bot push to the default branch do count, for the
 *   commits' own people as in anyone's push: GitHub's merge queue landing
 *   pull requests (Isaac, December 18, 2026), and any bot's squash merge of
 *   a linked account's pull request (Isaac, December 22, 2026).
 */

import {
  UNCOUNTED_MAX_EMAILS,
  messageLine,
  toCommitId,
  type UncountedNotice,
} from "./contract";
import { normalizeEmail } from "./email-hash";
import type { SquashArrival } from "./log";

/** One commit as a push delivery lists it (the fields counting reads). */
export interface PushCommitInput {
  readonly id: string;
  readonly distinct: boolean;
  readonly message: string;
  readonly author: {
    readonly email?: string | null | undefined;
    /** The author's GitHub username, when GitHub matched the email to one. */
    readonly username?: string | null | undefined;
  };
}

/** A push delivery, as counting reads it. */
export interface PushInput {
  readonly ref: string;
  readonly deleted: boolean;
  /** `owner/name`. */
  readonly repo: string;
  readonly defaultBranch: string;
  readonly sender: {
    readonly id: number;
    readonly login: string;
    readonly type?: string | undefined;
  };
  readonly commits: readonly PushCommitInput[];
}

/** A linked account that can hear this push's repo. */
export interface Candidate {
  readonly id: number;
  /** Its username at its last connect or refresh. */
  readonly login: string;
}

/** Who the push's people are, as the caller looked them up. */
export interface Directory {
  /** The linked accounts whose installations include the push's. */
  readonly candidates: readonly Candidate[];
  /**
   * Candidates by normalized email address (`normalizeEmail`), from their
   * keyed email hashes. Only addresses from `pushEmails` need be present.
   */
  readonly emailAccounts: ReadonlyMap<string, readonly number[]>;
}

/** One counted commit, before the log merges it with what it already has. */
export interface CountedCommit {
  readonly id: string;
  readonly repo: string;
  readonly branch: string;
  readonly defaultBranch: string;
  readonly receivedAt: number;
  readonly landedAt?: number;
  /** Ascending. */
  readonly accounts: readonly number[];
  /** Of `accounts`, those named only in a Co-authored-by line. Ascending. */
  readonly coAuthors: readonly number[];
  /** First line of the message, for the push only. Never stored or logged. */
  readonly message?: string;
}

export interface PushCount {
  readonly commits: readonly CountedCommit[];
  /** "Commits didn't count", for the pusher's devices. */
  readonly uncounted?: UncountedNotice;
  /**
   * The push's only commit, when it is new on the default branch (or a bot
   * landed it there): a squash merge, if a merged pull request names it (see
   * log.ts, `writeCounted`).
   */
  readonly squash?: SquashArrival;
}

/** The longest email address a "commits didn't count" notice carries. */
export const UNCOUNTED_EMAIL_MAX_LENGTH = 254;

const HEADS = "refs/heads/";

/** The branch a ref names, or null for a tag or anything else. */
export function branchOf(ref: string): string | null {
  return ref.startsWith(HEADS) && ref.length > HEADS.length
    ? ref.slice(HEADS.length)
    : null;
}

/** Whether a push was made by a bot account (an App or GitHub's own). */
export function isBotPush(push: Pick<PushInput, "sender">): boolean {
  return (
    push.sender.type === "Bot" ||
    push.sender.login.toLowerCase().endsWith("[bot]")
  );
}

/** GitHub's merge queue, which pushes the pull requests it merges. */
export const MERGE_QUEUE_LOGIN = "github-merge-queue[bot]";

/**
 * Whether a push is GitHub's merge queue landing pull requests on the
 * default branch. Its commits were first pushed to the queue's own
 * branches (`gh-readonly-queue/…`), which, being the bot's, count nothing,
 * so here they are `distinct: false` and land now. A login ending in
 * `[bot]` can't be a person's, so the name alone is enough.
 */
export function isMergeQueueLanding(
  push: Pick<PushInput, "ref" | "defaultBranch" | "sender">,
): boolean {
  return (
    push.sender.login.toLowerCase() === MERGE_QUEUE_LOGIN &&
    branchOf(push.ref) === push.defaultBranch
  );
}

/**
 * Whether a push is a bot's, other than the merge queue's landings: on its
 * own it says nothing about whose work the commits are.
 */
function isUnprovenBotPush(
  push: Pick<PushInput, "ref" | "defaultBranch" | "sender">,
): boolean {
  return isBotPush(push) && !isMergeQueueLanding(push);
}

const NOREPLY_DOMAIN = "@users.noreply.github.com";
const NOREPLY_WITH_ID = /^(\d+)\+[^@]+$/;

/**
 * What a GitHub no-reply address says about its owner: the numeric ID in
 * `ID+login@users.noreply.github.com`, or only the username in the older
 * `login@users.noreply.github.com`. Null for any other address.
 */
export function noreplyOwner(
  email: string,
): { readonly id: number } | { readonly login: string } | null {
  const address = normalizeEmail(email);
  if (!address.endsWith(NOREPLY_DOMAIN)) return null;
  const local = address.slice(0, -NOREPLY_DOMAIN.length);
  if (local === "") return null;
  const withId = NOREPLY_WITH_ID.exec(local);
  if (withId) {
    const id = Number(withId[1]);
    return Number.isSafeInteger(id) && id > 0 ? { id } : null;
  }
  return local.includes("+") ? null : { login: local };
}

const CO_AUTHOR_LINE = /^[ \t]*co-authored-by:[^<\r\n]*<([^>\r\n]+)>[ \t]*$/gim;

/**
 * The addresses in a message's `Co-authored-by` lines, anywhere in it: a
 * squash merge keeps each squashed commit's lines in its body as well as
 * GitHub's own after `---------`. The key is matched in any case.
 */
export function coAuthorEmails(message: string): string[] {
  const out: string[] = [];
  for (const match of message.matchAll(CO_AUTHOR_LINE)) {
    const email = match[1]?.trim();
    if (email) out.push(email);
  }
  return out;
}

/**
 * The addresses whose keyed hashes the caller should look up: every author
 * and co-author address in the push except no-reply ones, which name their
 * account themselves. Normalized, each once.
 */
export function pushEmails(push: Pick<PushInput, "commits">): string[] {
  const out = new Set<string>();
  const add = (email: string | null | undefined) => {
    if (!email || noreplyOwner(email) !== null) return;
    const normalized = normalizeEmail(email);
    if (normalized !== "") out.add(normalized);
  };
  for (const c of push.commits) {
    add(c.author.email);
    for (const email of coAuthorEmails(c.message)) add(email);
  }
  return [...out];
}

/**
 * Whether a push can count nothing, whoever it is for: a bot's push (but
 * the merge queue's landings and a possible squash merge), a deleted branch,
 * a tag, or a push with no commits.
 */
export function countsNothing(push: PushInput): boolean {
  const branch = branchOf(push.ref);
  if (branch === null || push.deleted || push.commits.length === 0) return true;
  return (
    isUnprovenBotPush(push) &&
    !(branch === push.defaultBranch && push.commits.length === 1)
  );
}

/**
 * Counts a push: one entry per commit that counts for at least one
 * candidate, in the push's order, and the notice for the pusher's devices.
 * Nothing for a push that `countsNothing`.
 */
export function countPush(
  push: PushInput,
  directory: Directory,
  receivedAt: number,
): PushCount {
  const branch = branchOf(push.ref);
  if (
    branch === null ||
    countsNothing(push) ||
    directory.candidates.length === 0
  ) {
    return { commits: [] };
  }
  const onDefault = branch === push.defaultBranch;
  const people = new People(push, directory);

  const commits: CountedCommit[] = [];
  const uncountedEmails = new Set<string>();
  let uncounted = 0;
  for (const c of push.commits) {
    // Already pushed before: counted where it first arrived, so only its
    // landing on the default branch is news.
    if (!c.distinct && !onDefault) continue;

    const authors = people.author(c.author);
    const coAuthors = new Set<number>();
    for (const email of coAuthorEmails(c.message)) {
      for (const id of people.byEmail(email)) {
        if (!authors.has(id)) coAuthors.add(id);
      }
    }

    // GitHub knows no account for the author's email, and the commit
    // doesn't count for the pusher another way.
    if (
      c.distinct &&
      authors.size === 0 &&
      !c.author.username &&
      !coAuthors.has(push.sender.id)
    ) {
      uncounted += 1;
      const email = c.author.email?.trim();
      if (email && email.length <= UNCOUNTED_EMAIL_MAX_LENGTH) {
        uncountedEmails.add(email);
      }
    }
    if (authors.size === 0 && coAuthors.size === 0) continue;

    const message = messageLine(c.message);
    commits.push({
      id: toCommitId(c.id),
      repo: push.repo,
      branch,
      defaultBranch: push.defaultBranch,
      receivedAt,
      ...(onDefault ? { landedAt: receivedAt } : {}),
      accounts: ascending([...authors, ...coAuthors]),
      coAuthors: ascending([...coAuthors]),
      ...(message !== undefined ? { message } : {}),
    });
  }

  // A squash merge's commit is new to the default branch. Through the merge
  // queue it was pushed to the queue's branch first, which counted nothing,
  // so there it arrives as `distinct: false`. Another bot may have staged it
  // on a branch of its own the same way.
  const only = push.commits.length === 1 ? push.commits[0] : undefined;
  const squashable =
    onDefault && only !== undefined && (only.distinct || isBotPush(push));
  const pusher = people.candidate(push.sender.id);
  return {
    commits,
    ...(uncounted > 0 && pusher !== undefined
      ? {
          uncounted: {
            account: pusher,
            count: uncounted,
            emails: [...uncountedEmails].slice(0, UNCOUNTED_MAX_EMAILS),
          },
        }
      : {}),
    ...(squashable
      ? {
          squash: {
            id: toCommitId(only.id),
            repo: push.repo,
            branch,
            receivedAt,
            ...(isUnprovenBotPush(push) ? { onlyIfPending: true } : {}),
          },
        }
      : {}),
  };
}

/** Matches a push's people to candidate accounts. */
class People {
  private readonly ids: ReadonlySet<number>;
  private readonly byLogin: ReadonlyMap<string, number>;

  constructor(
    private readonly push: PushInput,
    private readonly directory: Directory,
  ) {
    this.ids = new Set(directory.candidates.map((a) => a.id));
    this.byLogin = new Map(
      directory.candidates.map((a) => [a.login.toLowerCase(), a.id]),
    );
  }

  /** The ID, if it is a candidate's. */
  candidate(id: number): number | undefined {
    return this.ids.has(id) ? id : undefined;
  }

  /** The candidates a commit's author is: usually none or one. */
  author(author: PushCommitInput["author"]): Set<number> {
    const found = new Set<number>();
    const username = author.username?.toLowerCase();
    // The pusher's ID comes with the push: when they authored the commit,
    // their username matches and the ID is GitHub's own.
    if (username && username === this.push.sender.login.toLowerCase()) {
      const id = this.candidate(this.push.sender.id);
      if (id !== undefined) found.add(id);
    }
    if (author.email) {
      for (const id of this.byEmail(author.email)) found.add(id);
    }
    if (found.size === 0 && username) {
      const id = this.byLogin.get(username);
      if (id !== undefined) found.add(id);
    }
    return found;
  }

  /** The candidates an address belongs to. */
  byEmail(email: string): number[] {
    const owner = noreplyOwner(email);
    if (owner !== null) {
      const id =
        "id" in owner
          ? this.candidate(owner.id)
          : this.byLogin.get(owner.login.toLowerCase());
      return id !== undefined ? [id] : [];
    }
    const owners = this.directory.emailAccounts.get(normalizeEmail(email));
    return (owners ?? []).filter((id) => this.ids.has(id));
  }
}

function ascending(ids: readonly number[]): number[] {
  return [...new Set(ids)].sort((a, b) => a - b);
}
