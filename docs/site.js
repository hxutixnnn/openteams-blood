/* OpenTeams Blood landing page. Small demos, no dependencies. */

(function () {
	"use strict";

	/* the build / run tabs in the hero, and the copy button beside them */

	var cmdTabs = document.querySelectorAll("[data-cmd-tab]");
	var cmds = document.querySelectorAll("[data-cmd]");

	function showCmd(name) {
		cmds.forEach(function (el) {
			el.hidden = el.dataset.cmd !== name;
		});
		cmdTabs.forEach(function (el) {
			el.classList.toggle("is-on", el.dataset.cmdTab === name);
		});
	}

	cmdTabs.forEach(function (el) {
		el.addEventListener("click", function () {
			showCmd(el.dataset.cmdTab);
		});
	});

	/* copy the command on show, so the button always copies what is visible */

	document.querySelectorAll("[data-copy]").forEach(function (el) {
		el.addEventListener("click", function () {
			var text = "";
			cmds.forEach(function (p) {
				if (!p.hidden) {
					text = p.textContent.trim();
				}
			});
			copyText(text, el);
		});
	});

	function copyText(text, el) {
		var done = function () {
			el.textContent = "copied";
			window.setTimeout(function () {
				el.textContent = "copy";
			}, 1400);
		};
		if (navigator.clipboard && navigator.clipboard.writeText) {
			navigator.clipboard.writeText(text).then(done, function () {
				el.textContent = "select and copy";
			});
		} else {
			el.textContent = "select and copy";
		}
	}

	/* the light and dark screenshots */

	var shots = {
		light: "images/chat-light.png",
		dark: "images/chat-dark.png"
	};
	var shot = document.querySelector("[data-shot]");
	document.querySelectorAll("[data-shot-tab]").forEach(function (el) {
		el.addEventListener("click", function () {
			var name = el.dataset.shotTab;
			document.querySelectorAll("[data-shot-tab]").forEach(function (other) {
				other.classList.toggle("is-on", other === el);
			});
			if (shot && shots[name]) {
				shot.src = shots[name];
			}
		});
	});

	/* keep your place: one draft per chat */

	var chats = {
		design: {
			name: "Design review",
			sub: "Mac client · Pinned",
			av: "DR",
			avColor: "#7a5cd6",
			preview: "Let’s go with the second one.",
			msgs: [
				["Avery Kim", "I’ve got the last round of feedback."],
				["me", "Can we settle on an icon before lunch?"],
				["Morgan Chen", "Could we check the small sizes too?"]
			]
		},
		jordan: {
			name: "Jordan Lee",
			sub: "Chat · Pinned",
			av: "JL",
			avColor: "#c07a3e",
			preview: "The slides are ready.",
			msgs: [
				["Jordan Lee", "The slides are ready."],
				["me", "I will read them before the review."]
			]
		},
		planning: {
			name: "Planning",
			sub: "Chat · Muted",
			av: "PL",
			avColor: "#3f8a6b",
			preview: "I moved the review to Friday.",
			msgs: [
				["Priya L", "I moved the review to Friday."],
				["me", "Friday works. I will bring the sizes."]
			]
		},
		mac: {
			name: "Mac client",
			sub: "Channel · 6 unread",
			av: "#",
			avColor: "#5b5bd6",
			preview: "New build available",
			msgs: [
				["Sam Reyes", "New build available in the Mac client channel."],
				["me", "Downloading it now."]
			]
		}
	};

	var draftsDemo = document.querySelector("[data-drafts]");

	if (draftsDemo) {
		var drafts = {};
		var current = "design";
		var input = draftsDemo.querySelector("[data-drafts-input]");
		var msgsEl = draftsDemo.querySelector("[data-pane-msgs]");
		var hint = draftsDemo.querySelector("[data-draft-hint]");

		var render = function () {
			var chat = chats[current];

			draftsDemo.querySelector("[data-pane-name]").textContent = chat.name;
			draftsDemo.querySelector("[data-pane-sub]").textContent = chat.sub;

			var av = draftsDemo.querySelector("[data-pane-av]");
			av.textContent = chat.av;
			av.style.setProperty("--av", chat.avColor);

			msgsEl.textContent = "";
			chat.msgs.forEach(function (m) {
				var bub = document.createElement("div");
				bub.className = m[0] === "me" ? "bub me" : "bub";
				if (m[0] !== "me") {
					var who = document.createElement("small");
					who.textContent = m[0];
					bub.appendChild(who);
				}
				bub.appendChild(document.createTextNode(m[1]));
				msgsEl.appendChild(bub);
			});

			input.value = drafts[current] || "";
			hint.textContent = drafts[current]
				? "your draft came back with this chat"
				: "a draft is kept for each chat";

			draftsDemo.querySelectorAll("[data-chat]").forEach(function (el) {
				el.classList.toggle("is-on", el.dataset.chat === current);
			});
		};

		var remember = function () {
			var text = input.value;
			var preview = draftsDemo.querySelector('[data-preview="' + current + '"]');

			if (text.trim()) {
				drafts[current] = text;
			} else {
				delete drafts[current];
			}

			if (preview) {
				preview.textContent = text.trim() ? text : chats[current].preview;
				preview.classList.toggle("is-draft", !!text.trim());
			}

			hint.textContent = text.trim()
				? "kept for this chat until you reload the demo"
				: "a draft is kept for each chat";
		};

		input.addEventListener("input", remember);

		draftsDemo.querySelectorAll("[data-chat]").forEach(function (el) {
			el.addEventListener("click", function () {
				remember();
				current = el.dataset.chat;
				render();
			});
		});

		render();
	}

	/* search everything */

	var searchDemo = document.querySelector("[data-search]");

	if (searchDemo) {
		var index = [
			{kind: "people", name: "Avery Kim", where: "person", text: "Product design", av: "AK", color: "#7a5cd6"},
			{kind: "people", name: "Morgan Chen", where: "person", text: "Engineering", av: "MC", color: "#3f8a6b"},
			{kind: "people", name: "Jordan Lee", where: "person", text: "Product design", av: "JL", color: "#c07a3e"},
			{kind: "chats", name: "Design review", where: "chat", text: "Let’s go with the second one.", av: "DR", color: "#7a5cd6"},
			{kind: "chats", name: "Jordan Lee", where: "chat", text: "The slides are ready.", av: "JL", color: "#c07a3e"},
			{kind: "chats", name: "Planning", where: "chat", text: "I moved the review to Friday.", av: "PL", color: "#3f8a6b"},
			{kind: "chats", name: "Mac client", where: "channel", text: "New build available", av: "#", color: "#5b5bd6"},
			{kind: "messages", name: "Could we check the small sizes too?", where: "Design review", text: "Morgan Chen · 10:16", av: "MC", color: "#3f8a6b", chat: "design"},
			{kind: "messages", name: "The second one is easier to spot at a glance.", where: "Design review", text: "Avery Kim · 10:22", av: "AK", color: "#7a5cd6", chat: "design"},
			{kind: "messages", name: "I bumped up the contrast on the dark version.", where: "Design review", text: "you · 10:12", av: "YO", color: "#5261c5", chat: "design"},
			{kind: "messages", name: "New build available", where: "Mac client", text: "Sam Reyes · 10:05", av: "#", color: "#5b5bd6", chat: "mac"},
			{kind: "messages", name: "Welcome to the team!", where: "Announcements", text: "Priya L · 10:00", av: "PL", color: "#3f8a6b", chat: "ann"}
		];
		var searchInput = searchDemo.querySelector("[data-search-input]");
		var results = searchDemo.querySelector("[data-search-results]");
		var mode = "teams";
		var groupNames = {people: "people", chats: "chats", messages: "messages"};

		var mark = function (text, q) {
			var frag = document.createDocumentFragment();
			if (!q) {
				frag.appendChild(document.createTextNode(text));
				return frag;
			}
			var lower = text.toLowerCase();
			var at = lower.indexOf(q);
			if (at < 0) {
				frag.appendChild(document.createTextNode(text));
				return frag;
			}
			frag.appendChild(document.createTextNode(text.slice(0, at)));
			var m = document.createElement("mark");
			m.textContent = text.slice(at, at + q.length);
			frag.appendChild(m);
			frag.appendChild(document.createTextNode(text.slice(at + q.length)));
			return frag;
		};

		var row = function (item, q) {
			var el = document.createElement("div");
			el.className = "result";

			var av = document.createElement("span");
			av.className = "av";
			av.style.setProperty("--av", item.color);
			av.textContent = item.av;

			var main = document.createElement("span");
			main.className = "chat-main";

			var name = document.createElement("span");
			name.className = "result-name";
			name.appendChild(mark(item.name, q));

			var where = document.createElement("span");
			where.className = "result-where";
			where.textContent = " " + item.where;

			var br = document.createElement("br");

			var text = document.createElement("span");
			text.className = "result-text";
			text.appendChild(mark(item.text, q));

			main.appendChild(name);
			main.appendChild(where);
			main.appendChild(br);
			main.appendChild(text);

			el.appendChild(av);
			el.appendChild(main);
			return el;
		};

		var draw = function () {
			var q = searchInput.value.trim().toLowerCase();
			results.textContent = "";

			var pool = index;
			if (mode === "find") {
				pool = index.filter(function (item) {
					return item.kind === "messages" && item.chat === "design";
				});
			}

			var picked = q
				? pool.filter(function (item) {
					return (item.name + " " + item.text + " " + item.where).toLowerCase().indexOf(q) >= 0;
				})
				: pool.slice(0, 5);

			if (!picked.length) {
				var empty = document.createElement("div");
				empty.className = "result-empty";
				empty.textContent = "no matches for “" + searchInput.value.trim() + "”";
				results.appendChild(empty);
				return;
			}

			if (!q) {
				var recent = document.createElement("div");
				recent.className = "result-group";
				recent.textContent = mode === "find" ? "in this conversation" : "recent";
				results.appendChild(recent);
			}

			["people", "chats", "messages"].forEach(function (kind) {
				var group = picked.filter(function (item) {
					return item.kind === kind;
				});
				if (!group.length) {
					return;
				}
				var label = document.createElement("div");
				label.className = "result-group";
				label.textContent = mode === "find" ? "in design review" : groupNames[kind];
				results.appendChild(label);
				group.forEach(function (item) {
					results.appendChild(row(item, q));
				});
			});
		};

		searchInput.addEventListener("input", draw);

		document.querySelectorAll("[data-search-tab]").forEach(function (el) {
			el.addEventListener("click", function () {
				mode = el.dataset.searchTab;
				document.querySelectorAll("[data-search-tab]").forEach(function (other) {
					other.classList.toggle("is-on", other === el);
				});
				searchInput.value = "";
				searchInput.placeholder = mode === "find" ? "Find in Design review" : "Search Teams";
				draw();
				searchInput.focus();
			});
		});

		draw();
	}

	/* follow a thread: wide beside the chat, narrow over it */

	var threadDemo = document.querySelector("[data-thread]");
	if (threadDemo) {
		document.querySelectorAll("[data-thread-mode]").forEach(function (el) {
			el.addEventListener("click", function () {
				threadDemo.dataset.mode = el.dataset.threadMode;
				document.querySelectorAll("[data-thread-mode]").forEach(function (other) {
					other.classList.toggle("is-on", other === el);
				});
			});
		});
	}

	/* send later */

	var schedule = document.querySelector("[data-schedule]");
	if (schedule) {
		var clip = schedule.querySelector("[data-clip]");
		var menu = schedule.querySelector("[data-menu]");
		var menuMain = schedule.querySelector("[data-menu-main]");
		var menuTimes = schedule.querySelector("[data-menu-times]");
		var schedInput = schedule.querySelector("[data-sched-input]");
		var schedChat = schedule.querySelector("[data-sched-chat]");

		var openMenu = function (open) {
			menu.hidden = !open;
			menu.classList.toggle("is-open", open);
			clip.setAttribute("aria-expanded", open ? "true" : "false");
			if (!open) {
				menuMain.hidden = false;
				menuTimes.hidden = true;
			}
		};

		clip.addEventListener("click", function (e) {
			e.stopPropagation();
			openMenu(menu.hidden);
		});

		menu.addEventListener("click", function (e) {
			e.stopPropagation();
		});

		menuMain.querySelector('[data-menu-item="later"]').addEventListener("click", function () {
			menuMain.hidden = true;
			menuTimes.hidden = false;
		});

		menuMain.querySelectorAll("[data-menu-item]").forEach(function (item) {
			if (item.dataset.menuItem === "later") {
				return;
			}
			item.addEventListener("click", function () {
				openMenu(false);
			});
		});

		menuTimes.querySelectorAll("[data-send-at]").forEach(function (el) {
			el.addEventListener("click", function () {
				var row = document.createElement("div");
				row.className = "sched";

				var clock = document.createElement("span");
				clock.className = "clock";
				clock.textContent = "◷";

				var text = document.createElement("span");
				var body = schedInput.value.trim() || "Can we settle on an icon before lunch?";
				text.textContent = body;
				schedInput.value = "";

				var when = document.createElement("span");
				when.className = "when";
				when.textContent = "scheduled · " + el.dataset.sendAt;

				var cancel = document.createElement("button");
				cancel.className = "cancel";
				cancel.type = "button";
				cancel.textContent = "✕";
				cancel.setAttribute("aria-label", "Cancel this scheduled message");
				cancel.addEventListener("click", function () {
					row.remove();
				});

				row.appendChild(clock);
				row.appendChild(text);
				row.appendChild(when);
				row.appendChild(cancel);
				schedChat.appendChild(row);
				openMenu(false);
			});
		});

		document.addEventListener("click", function () {
			if (!menu.hidden) {
				openMenu(false);
			}
		});

		document.addEventListener("keydown", function (e) {
			if (e.key === "Escape" && !menu.hidden) {
				openMenu(false);
			}
		});
	}
})();
