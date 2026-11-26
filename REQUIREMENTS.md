# Project Overview

**Project Name:** People's App  
**Full Name:** People's App — Personal Relationship Management App  
**Domain:** Artificial Intelligence, Natural Language Processing (NLP), Personal Productivity, and Mobile Application Development.

People's App is an AI-powered Personal Relationship Management (PRM) mobile application designed to help users manage personal and professional connections, remember important information about people, maintain conversation history, track promises and commitments, and schedule meaningful follow-ups.

The application aims to bridge the gap between traditional contact management, personal memory, task management, and follow-up scheduling. Rather than simply storing contact information, it allows users to build contextual profiles of people they know by recording conversation notes, personal details, interests, important dates, commitments, and interaction history.

The AI component processes natural-language notes entered by users to identify relevant memories, possible commitments, important dates, and follow-up actions. Extracted information is presented for user review and confirmation before being saved. Confirmed information is organized within the relevant person's profile and can be used to generate reminders and follow-up schedules.

The central workflow of the application is:

**Person → Conversation → Memory → Commitment → Reminder → Follow-Up**

### Target Audience

- Students who want to maintain connections with classmates, friends, mentors, and professors.
- Professionals who want to organize their networks and remember important conversations.
- Individuals who struggle to remember details about people they meet.
- Users who want to keep track of promises, tasks, and follow-up activities related to people.
- Individuals who want a centralized personal relationship-management system.

### Project Goals

- Centralize people, memories, conversations, and commitments.
- Reduce manual data entry through AI-assisted natural-language processing.
- Help users remember contextual information about people.
- Prevent forgotten promises and pending actions through reminders.
- Suggest follow-up schedules based on user preferences and availability.
- Provide a simple, accessible, and privacy-conscious mobile experience.

---

# Core Features

## 1. People Management

- Add, edit, delete, and view people.
- Store basic contact information such as:
  - Full name.
  - Phone number.
  - Email address.
  - Relationship category.
  - Optional profile picture.
- Categorize people into groups such as friends, family, classmates, colleagues, mentors, and other custom categories.
- Store how the user met the person.
- Store relationship-related notes.
- Set preferred contact frequency.
- Set preferred follow-up days and times.
- Search and filter people.
- View individual profiles with memories, conversations, commitments, and follow-up information.
- Access quick communication actions such as calling, messaging, emailing, or opening WhatsApp where supported.

## 2. Conversation Management

- Add conversation notes manually.
- Associate every conversation with a person.
- Store the date and time of the interaction.
- Support free-text or natural-language input.
- Allow users to edit and delete conversation records.
- Maintain an interaction history for each person.
- Provide a timeline of conversations, memories, commitments, and completed follow-ups.

## 3. AI-Based Information Extraction

- Analyze natural-language conversation notes.
- Identify the person associated with the note.
- Extract potentially useful information such as:
  - Interests.
  - Hobbies.
  - Current activities.
  - Personal milestones.
  - Important dates.
  - Events.
  - Tasks and promised actions.
  - Follow-up requirements.
- Generate structured information from unstructured text.
- Return AI results in a structured format such as JSON.
- Validate AI responses before they are presented to the application.
- Allow the user to review, edit, approve, or reject extracted information.
- Save extracted information only after user confirmation.
- Avoid silently modifying stored records through AI-generated content.

## 4. Memory Management

- Store important information associated with a person.
- Link memories to the appropriate person and, optionally, to the conversation from which they originated.
- Categorize memories where appropriate.
- Allow users to edit, delete, and search memories.
- Support memory retrieval through person profiles and search.
- Allow users to mark memories as important.
- Maintain contextual information rather than only storing generic notes.

Example memory:
- Person: Rahul.
- Memory: Learning Kotlin.
- Memory: Preparing for a hackathon.
- Source: Conversation note.
- Date recorded: Conversation date.

## 5. Commitment and Promise Tracking

- Record promises and commitments made by the user.
- Associate each commitment with a person.
- Store a commitment description.
- Store a due date when available.
- Store completion status.
- Allow users to mark commitments as completed.
- Allow users to reschedule, snooze, or edit commitments.
- Generate reminders for upcoming and overdue commitments.
- Allow commitments to originate from manually entered tasks or AI-extracted conversation notes.
- Link commitments to the originating conversation where applicable.

Example:
- Person: Priya.
- Commitment: Send DBMS notes.
- Due date: Tomorrow.
- Status: Pending.

## 6. Intelligent Follow-Up Scheduling

- Allow users to define contact frequency for each person.
- Support configurable contact intervals such as:
  - Every few days.
  - Weekly.
  - Biweekly.
  - Monthly.
  - Custom intervals.
- Store the last interaction date.
- Store preferred contact days and times.
- Store user availability windows.
- Calculate or suggest future follow-up dates.
- Avoid scheduling follow-ups outside user-selected availability where possible.
- Allow users to modify suggested follow-up schedules.
- Recalculate follow-up dates when relevant scheduling preferences change.
- Maintain follow-up history.

## 7. Reminder and Notification System

- Generate reminders for:
  - Upcoming follow-ups.
  - Pending commitments.
  - Overdue commitments.
  - Important dates.
  - User-defined tasks.
- Schedule local notifications.
- Allow users to snooze reminders.
- Allow users to reschedule reminders.
- Allow users to mark reminders as completed.
- Ensure reminders are not unnecessarily duplicated.
- Handle scheduling updates when relevant dates or tasks change.
- Support reliable reminder scheduling on supported Android devices.

## 8. Important Dates and Events

- Store birthdays.
- Store anniversaries.
- Store interviews.
- Store examinations.
- Store competitions.
- Store meetings.
- Store project deadlines.
- Store personal milestones.
- Associate important dates with people.
- Generate reminders before or on the relevant dates.
- Allow users to customize reminder timing.

## 9. Natural-Language Search and AI Assistant

- Allow users to search stored information using natural language.
- Retrieve relevant memories, conversations, and commitments from the database.
- Support queries such as:
  - "What do I know about Rahul?"
  - "What did I promise Priya?"
  - "Who is learning Kotlin?"
  - "Who has an interview next week?"
  - "Which commitments are pending?"
  - "Who haven't I contacted recently?"
- Use stored information as the basis for responses.
- Avoid inventing information that is not present in stored records.
- Clearly distinguish retrieved facts from AI-generated suggestions.

## 10. Home Dashboard

- Display people needing attention.
- Display upcoming follow-ups.
- Display pending commitments.
- Display overdue commitments.
- Display upcoming important dates.
- Display quick actions for adding people, notes, and commitments.
- Provide an overview of daily relationship-management activities.
- Display notification and reminder summaries.

## 11. Person Timeline

- Display chronological interaction history.
- Include conversation notes.
- Include memories.
- Include commitments.
- Include completed follow-ups.
- Include important dates where relevant.
- Provide access to the related records.
- Allow users to add new interactions directly from the profile.

## 12. Privacy and Data Management

- Provide user-controlled information management.
- Allow users to edit and delete personal records.
- Provide appropriate privacy controls.
- Support app lock through PIN or biometric authentication where implemented.
- Keep AI API credentials on the backend.
- Avoid exposing secret API keys in the mobile application.
- Use secure communication between the application and backend.
- Allow users to review AI-generated information before saving.
- Consider data export and optional backup functionality as future or extended features.

---

# Tech Stack & Architecture

## 1. Proposed Technology Stack

| Layer | Technology | Responsibility |
|---|---|---|
| Mobile Frontend | Flutter | Android mobile application UI and interaction |
| Programming Language | Dart | Flutter application development |
| Backend | Python Flask | REST API, server-side processing, AI integration |
| Backend Language | Python | Business logic, validation, API development |
| Local Database | SQLite | Store people, conversations, memories, commitments, and reminders |
| AI Service | AI Language Model API | Natural-language understanding, memory extraction, commitment detection, and summarization |
| Notification System | Flutter-compatible local notification packages and Android scheduling facilities | Reminder and notification delivery |
| Development Environment | Android Studio / VS Code | Application development |
| Version Control | Git / GitHub | Source-code management and collaboration |

## 2. System Architecture

The application follows a modular architecture with separation between presentation, application logic, local data persistence, backend processing, AI services, and notification scheduling.

### Presentation Layer

**Technology:** Flutter and Dart.

Responsibilities:

- Display application screens.
- Manage navigation.
- Collect user input.
- Display people, memories, commitments, and reminders.
- Display AI-generated suggestions.
- Allow users to approve, edit, or reject AI-extracted information.
- Communicate with application services and backend APIs.

Main UI components:

- Home Dashboard.
- People List.
- Person Profile.
- Conversation Notes.
- Memory Management.
- Commitment Management.
- Reminder Management.
- AI Assistant/Search.
- Settings.

### Application Logic Layer

Responsibilities:

- Validate user input.
- Manage people-related operations.
- Manage conversations and memories.
- Manage commitment workflows.
- Calculate follow-up dates.
- Process user-approved AI results.
- Coordinate database operations.
- Coordinate reminder scheduling.
- Handle application state and errors.

The application logic should remain modular and separated from the presentation layer.

### Local Data Layer

**Technology:** SQLite.

Responsibilities:

- Persist people records.
- Persist conversations.
- Persist memories.
- Persist commitments.
- Persist important dates.
- Persist reminder metadata.
- Provide searchable and retrievable information.
- Support CRUD operations.

The local database acts as the primary storage layer for the proposed initial implementation.

### Backend Layer

**Technology:** Python Flask.

Responsibilities:

- Provide REST API endpoints.
- Receive conversation notes and AI-processing requests.
- Communicate with the AI Language Model API.
- Validate incoming requests.
- Validate AI responses.
- Convert AI responses into structured data.
- Return results to the mobile application.
- Keep AI credentials and server-side configuration outside the mobile application.

### AI Processing Layer

Responsibilities:

- Analyze natural-language notes.
- Extract relevant memories.
- Identify possible commitments.
- Identify dates and events.
- Summarize conversations where appropriate.
- Return structured information.
- Support natural-language queries against relevant stored information when implemented.

AI-generated information should be treated as a suggestion. The application should validate the response and obtain user confirmation before saving extracted information.

### Notification Layer

Responsibilities:

- Schedule local reminders.
- Manage reminder updates.
- Trigger notifications.
- Handle completion and snooze actions.
- Handle rescheduling.
- Maintain reminder status.
- Support reliable scheduling on supported devices.

## 3. Architecture Diagram

```text
┌───────────────────────────────────────────────┐
│               FLUTTER MOBILE APP              │
│                  (Dart)                       │
│                                               │
│  Home | People | Memories | Promises | Search │
└──────────────────────┬────────────────────────┘
                       │
                       ▼
┌───────────────────────────────────────────────┐
│             APPLICATION LOGIC                │
│                                               │
│  Validation | People | Memory | Commitments   │
│  Scheduling | User Confirmation | Navigation  │
└──────────────┬──────────────────┬─────────────┘
               │                  │
               ▼                  ▼
┌───────────────────────┐  ┌─────────────────────┐
│     SQLITE DATABASE   │  │   FLASK REST API    │
│                       │  │     (Python)         │
│  People               │  │                     │
│  Conversations         │  │  AI Processing      │
│  Memories              │  │  Validation         │
│  Commitments           │  │  Structured Output  │
│  Important Dates       │  └──────────┬──────────┘
│  Reminder Records      │             │
└───────────────────────┘             ▼
                              ┌─────────────────────┐
                              │   AI LANGUAGE MODEL  │
                              │        API          │
                              │                     │
                              │ Memory Extraction   │
                              │ Promise Detection   │
                              │ Date Extraction     │
                              │ Summarization      │
                              └─────────────────────┘

┌───────────────────────────────────────────────┐
│          LOCAL NOTIFICATION SYSTEM            │
│                                               │
│  Follow-ups | Commitments | Important Dates   │
└───────────────────────────────────────────────┘
```

## 4. AI Processing Workflow

1. User enters a natural-language conversation note.
2. Flutter collects and submits the note.
3. The backend receives the request through a Flask REST API.
4. The backend sends the relevant input to the AI service.
5. The AI returns structured information.
6. The backend validates the returned structure and data.
7. Flutter displays the proposed extracted information.
8. The user reviews, edits, approves, or rejects it.
9. Approved information is stored in SQLite.
10. The application schedules relevant reminders.

### Example AI Response Structure

```json
{
  "person_name": "Rahul",
  "memories": [
    "Learning Kotlin",
    "Preparing for a hackathon next month"
  ],
  "commitments": [
    {
      "description": "Send Android resources",
      "due_date": "YYYY-MM-DD",
      "status": "pending"
    }
  ],
  "important_dates": [],
  "requires_user_confirmation": true
}
```

Dates should be normalized and validated, and the application should not invent a due date when one was not specified.

## 5. Database Design

The proposed initial database uses SQLite with relational tables and foreign keys.

Recommended entities:

- Person.
- Conversation.
- Memory.
- Commitment.
- ImportantDate.
- Reminder.
- Category or Tag (optional extension).

The database should support CRUD operations, search, record linking, and persistent reminder metadata.

## 6. Architectural Principles

- Separation of concerns.
- Modular application development.
- User-confirmed AI data extraction.
- Local-first persistence for the initial application.
- Secure backend handling of AI credentials.
- API-based communication between mobile application and backend.
- Reliable reminder scheduling.
- Data validation.
- Maintainability and extensibility.
- Privacy-conscious design.

---

# Data Model

The proposed data model consists of relational entities linked through identifiers and foreign keys.

## 1. Person

Represents an individual the user knows.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| name | String | Full name |
| phone | String, Nullable | Phone number |
| email | String, Nullable | Email address |
| category | String, Nullable | Relationship category |
| profile_image_path | String, Nullable | Local image reference |
| how_met | String, Nullable | Context in which the person was met |
| notes | Text, Nullable | General notes |
| contact_frequency_days | Integer, Nullable | Preferred follow-up interval |
| preferred_days | String / JSON, Nullable | Preferred days for contact |
| preferred_time | String, Nullable | Preferred contact time |
| last_contacted_at | DateTime, Nullable | Last interaction date |
| next_follow_up_at | DateTime, Nullable | Calculated or selected follow-up date |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last modification time |

### Relationships

- One Person can have many Conversations.
- One Person can have many Memories.
- One Person can have many Commitments.
- One Person can have many ImportantDates.
- One Person can have many Reminders.
- One Person can optionally belong to multiple Categories/Tags if implemented.

## 2. Conversation

Represents an interaction or conversation with a person.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| person_id | Integer / UUID | Foreign key referencing Person |
| conversation_date | DateTime | Date and time of interaction |
| raw_note | Text | Original user-entered conversation note |
| summary | Text, Nullable | Conversation summary |
| source | String, Nullable | Manual input or other source |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last modification time |

### Relationships

- Each Conversation belongs to one Person.
- A Conversation can produce multiple Memories.
- A Conversation can produce multiple Commitments.
- A Conversation can optionally reference ImportantDates.
- AI-extracted records should reference the originating conversation where appropriate.

## 3. Memory

Represents contextual information the user wants to remember about a person.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| person_id | Integer / UUID | Foreign key referencing Person |
| conversation_id | Integer / UUID, Nullable | Source Conversation |
| content | Text | Memory content |
| memory_category | String, Nullable | Interest, milestone, preference, etc. |
| importance | Integer, Nullable | User-defined importance |
| source | String, Nullable | Manual or AI-assisted |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last modification time |

### Relationships

- Each Memory belongs to one Person.
- A Memory can optionally belong to one Conversation.
- Memories can be searched and displayed within a person's profile.

## 4. Commitment

Represents an action the user has promised or intends to complete.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| person_id | Integer / UUID | Foreign key referencing Person |
| conversation_id | Integer / UUID, Nullable | Source Conversation |
| description | Text | Commitment description |
| due_date | DateTime, Nullable | Deadline |
| status | String | Pending, Completed, Snoozed, Cancelled |
| priority | String, Nullable | Optional priority |
| source | String, Nullable | Manual or AI-extracted |
| completed_at | DateTime, Nullable | Completion time |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last modification time |

### Relationships

- Each Commitment belongs to one Person.
- A Commitment can optionally reference one Conversation.
- A Commitment can have one or more Reminder records.
- A Commitment can be linked to relevant Memories where appropriate.

## 5. ImportantDate

Represents an important event associated with a person.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| person_id | Integer / UUID | Foreign key referencing Person |
| title | String | Event title |
| date | Date / DateTime | Event date |
| event_type | String, Nullable | Birthday, interview, exam, etc. |
| notes | Text, Nullable | Additional information |
| recurring | Boolean | Whether the event repeats |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last modification time |

### Relationships

- Each ImportantDate belongs to one Person.
- ImportantDates can have associated Reminders.

## 6. Reminder

Represents a scheduled notification or reminder.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| person_id | Integer / UUID, Nullable | Related Person |
| commitment_id | Integer / UUID, Nullable | Related Commitment |
| important_date_id | Integer / UUID, Nullable | Related ImportantDate |
| title | String | Reminder title |
| description | Text, Nullable | Reminder description |
| scheduled_at | DateTime | Scheduled time |
| status | String | Scheduled, Completed, Snoozed, Cancelled |
| reminder_type | String | Follow-up, Commitment, Important Date, Custom |
| notification_identifier | String, Nullable | Platform notification reference |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last modification time |

### Relationships

- A Reminder can optionally belong to a Person.
- A Reminder can optionally reference a Commitment.
- A Reminder can optionally reference an ImportantDate.
- A Reminder should be associated with the relevant record where possible.

## 7. Category / Tag (Optional Extension)

Represents a user-defined group or category.

| Field | Type | Description |
|---|---|---|
| id | Integer / UUID | Primary key |
| name | String | Category name |
| description | String, Nullable | Category description |
| created_at | DateTime | Record creation time |

### Relationship

- A Person may belong to one or more categories.
- If multiple categories per person are supported, use a many-to-many junction table such as PersonCategory.

## 8. Entity Relationship Overview

```text
PERSON
  │
  ├──────────< CONVERSATION
  │                  │
  │                  ├──────────< MEMORY
  │                  │
  │                  └──────────< COMMITMENT
  │
  ├──────────< MEMORY
  │
  ├──────────< COMMITMENT
  │                    │
  │                    └──────────< REMINDER
  │
  ├──────────< IMPORTANT_DATE
  │                    │
  │                    └──────────< REMINDER
  │
  └──────────< REMINDER
```

## 9. Data Management Requirements

- Enforce foreign-key relationships where appropriate.
- Validate required fields.
- Use appropriate date and time representations.
- Maintain record timestamps.
- Prevent invalid commitment statuses.
- Support search by person name and stored information.
- Support editing and deleting records.
- Preserve the originating conversation when linking AI-generated memories and commitments.
- Handle reminder updates when relevant data changes.
- Avoid unnecessary duplicate records.
- Store only user-approved AI-extracted information.

---

# User Flows & UI Requirements

## 1. Application Navigation

The application should use simple, intuitive navigation.

Recommended bottom navigation:

- Home.
- People.
- Promises.
- Memories / Search.
- Settings.

Conversation history, follow-up details, and important dates should be accessible through individual profiles and related screens.

## 2. Home Dashboard

### Purpose

Provide a centralized overview of the user's upcoming relationship-management activities.

### UI Components

- Greeting/header.
- Today's follow-ups.
- Pending commitments.
- Overdue commitments.
- Upcoming important dates.
- Recently added people.
- Quick action buttons.
- Search shortcut.

### Quick Actions

- Add Person.
- Add Conversation Note.
- Add Commitment.
- Search Memories.

### Dashboard Flow

```text
HOME
 │
 ├── Today's Follow-ups
 │      └── Person Profile
 │
 ├── Pending Promises
 │      └── Commitment Details
 │
 ├── Upcoming Important Dates
 │      └── Person Profile
 │
 ├── Recently Added People
 │      └── Person Profile
 │
 ├── Add Person
 │
 ├── Add Conversation
 │
 └── AI Search
```

## 3. People List Screen

### Purpose

Display and organize all saved people.

### UI Components

- Search bar.
- People list/cards.
- Profile picture or initials.
- Name.
- Relationship category.
- Last contacted date.
- Next follow-up date.
- Follow-up status.
- Add Person button.
- Filter and sort controls.

### Functional Requirements

- Search by name.
- Filter by category.
- Sort by name or follow-up date.
- Open a person's profile.
- Add new person.
- Edit or delete person records.

### Flow

Home → People → Search / Select Person → Person Profile.

## 4. Add Person Screen

### Purpose

Allow users to create a new person record.

### Input Fields

- Name.
- Phone number.
- Email.
- Category.
- How they met.
- General notes.
- Preferred contact frequency.
- Preferred contact days.
- Preferred contact time.
- Optional profile picture.

### Actions

- Save.
- Cancel.

### Flow

People List → Add Person → Enter Details → Save → Person Profile.

## 5. Person Profile Screen

### Purpose

Provide a centralized view of all information associated with an individual.

### UI Components

- Person name.
- Profile image or initials.
- Contact details.
- Relationship category.
- How they met.
- Last contacted date.
- Next follow-up date.
- Preferred contact frequency.
- Preferred availability.
- Memory section.
- Conversation history.
- Commitment section.
- Important dates.
- Timeline.
- Quick communication actions.

### Actions

- Edit Person.
- Add Conversation.
- Add Memory.
- Add Commitment.
- View Timeline.
- Schedule Follow-up.
- Call.
- Message.
- Email.
- Open WhatsApp where supported.
- Delete Person.

### Flow

People List → Person Profile → Conversations / Memories / Commitments / Timeline / Follow-Up.

## 6. Add Conversation Screen

### Purpose

Allow users to record conversation details in natural language.

### UI Components

- Person selector or preselected person.
- Date and time.
- Text input area.
- Optional conversation title.
- Analyze with AI button.
- Save Manually button.
- Cancel button.

### Example Input

"I met Rahul today. He is learning Kotlin and preparing for a hackathon next month. I promised to send him Android resources tomorrow."

### Actions

- Enter or edit conversation note.
- Analyze note using AI.
- Save without AI analysis.
- Cancel.

### Flow

Person Profile → Add Conversation → Enter Note → Analyze with AI → AI Review Screen.

## 7. AI Extraction Review Screen

### Purpose

Allow the user to review AI-extracted information before saving it.

### UI Components

- Original conversation note.
- Extracted person.
- Extracted memories.
- Extracted commitments.
- Extracted dates.
- Suggested follow-up actions.
- Edit controls.
- Approve checkbox or selection controls where appropriate.
- Save Confirmed Information button.
- Reject or Cancel button.

### Functional Requirements

- Display extracted information clearly.
- Allow editing of extracted data.
- Allow removal of incorrect suggestions.
- Allow users to select which information should be saved.
- Require confirmation before database updates.
- Handle incomplete or uncertain information.
- Avoid inventing dates.
- Save approved information to the relevant person.
- Link extracted records to the source conversation where applicable.

### Flow

Conversation Note → AI Analysis → Review → Edit / Approve → Save → Person Profile.

## 8. Memory Management Screen

### Purpose

View and manage contextual information associated with people.

### UI Components

- Memory list.
- Person name.
- Memory content.
- Memory category.
- Source conversation where available.
- Date added.
- Importance indicator where implemented.
- Search.
- Edit and delete actions.

### Actions

- Add Memory.
- Edit Memory.
- Delete Memory.
- Search Memories.
- Open Person Profile.
- View source conversation.

### Flow

Person Profile → Memories → Add / Edit / Search Memory.

## 9. Commitment Management Screen

### Purpose

Track promises and tasks associated with people.

### UI Components

- Commitment title.
- Associated person.
- Due date.
- Status.
- Priority where implemented.
- Reminder details.
- Completion action.
- Snooze action.
- Reschedule action.

### Filters

- Pending.
- Completed.
- Overdue.
- Upcoming.
- Snoozed.

### Actions

- Add Commitment.
- Edit Commitment.
- Mark Complete.
- Snooze.
- Reschedule.
- Cancel.
- Open Person Profile.

### Flow

Home → Pending Promises → Commitment Details → Complete / Snooze / Reschedule.

## 10. Add Commitment Screen

### Purpose

Allow users to manually create a commitment.

### Input Fields

- Person.
- Commitment description.
- Due date.
- Due time where applicable.
- Priority where implemented.
- Reminder time.
- Notes.

### Actions

- Save.
- Cancel.

### Flow

Home or Person Profile → Add Commitment → Enter Details → Save → Schedule Reminder.

## 11. Follow-Up Scheduling Screen

### Purpose

Allow users to manage contact frequency and schedule future follow-ups.

### UI Components

- Person name.
- Last contacted date.
- Contact frequency.
- Preferred contact days.
- Preferred contact time.
- Availability windows.
- Suggested follow-up date.
- Reminder settings.
- Follow-up history.

### Actions

- Edit contact frequency.
- Change preferred days.
- Change preferred time.
- Set availability.
- Schedule follow-up.
- Snooze.
- Mark contacted.
- Reschedule.

### Flow

Person Profile → Follow-Up Scheduling → Select Preferences → Calculate / Suggest Date → Confirm → Schedule Notification.

## 12. Important Dates Screen

### Purpose

Manage important dates associated with people.

### UI Components

- Event title.
- Person.
- Event date.
- Event type.
- Notes.
- Recurrence.
- Reminder settings.

### Actions

- Add Important Date.
- Edit.
- Delete.
- Schedule Reminder.

### Flow

Person Profile → Important Dates → Add Event → Save → Schedule Reminder.

## 13. AI Assistant and Search Screen

### Purpose

Provide natural-language retrieval of stored information.

### UI Components

- Search input.
- Search history where implemented.
- AI response area.
- Relevant person links.
- Relevant memories.
- Related commitments.
- Related conversations.

### Example Queries

- "What do I know about Rahul?"
- "What did I promise Priya?"
- "Who is learning Kotlin?"
- "Who has an interview next week?"
- "Show my pending commitments."
- "Who haven't I contacted recently?"

### Functional Requirements

- Search stored information.
- Retrieve relevant records.
- Provide contextually relevant responses.
- Link results to the underlying person or record.
- Avoid hallucinating information.
- Clearly distinguish retrieved facts from suggestions.

### Flow

Search / AI Assistant → Enter Query → Retrieve Relevant Information → Display Answer and Related Records → Open Record.

## 14. Notification Interaction Flow

### Notification Types

- Follow-up reminders.
- Commitment reminders.
- Overdue commitments.
- Important-date reminders.
- User-defined reminders.

### Notification Actions

- Open related person.
- Open commitment.
- Mark completed where supported.
- Snooze where supported.
- Reschedule from the relevant screen.

### Flow

Scheduled Reminder → Notification → User Action → Open Relevant Screen → Complete / Snooze / Reschedule.

## 15. Settings Screen

### Purpose

Allow users to configure application preferences and privacy settings.

### UI Components

- Notification settings.
- Default follow-up preferences.
- Availability settings.
- App lock settings where implemented.
- Privacy settings.
- Data management.
- Export or backup options where implemented.
- AI processing settings.
- About Application.

### Functional Requirements

- Configure notification preferences.
- Configure availability.
- Manage default follow-up preferences.
- Manage privacy settings.
- Manage stored information.
- Delete data.
- Configure supported app-lock options.

## 16. Overall User Journey

```text
                    HOME DASHBOARD
                         │
          ┌──────────────┼────────────────┐
          │              │                │
          ▼              ▼                ▼
     PEOPLE LIST     PROMISES        AI SEARCH
          │              │                │
          ▼              ▼                ▼
    PERSON PROFILE  COMMITMENT       SEARCH RESULTS
          │         DETAILS               │
    ┌─────┼─────┐       │                ▼
    │     │     │       ▼           RELATED RECORDS
    ▼     ▼     ▼    COMPLETE /
 CONV.  MEMORY  FOLLOW-UP  SNOOZE
    │
    ▼
 CONVERSATION NOTE
    │
    ▼
  AI ANALYSIS
    │
    ▼
 REVIEW & CONFIRM
    │
    ▼
 SAVE APPROVED DATA
    │
 ┌──┼───────────┐
 ▼  ▼           ▼
MEMORY  COMMITMENT  IMPORTANT DATE
          │
          ▼
     SCHEDULE REMINDER
          │
          ▼
       NOTIFICATION
          │
          ▼
     FOLLOW-UP ACTION
          │
          ▼
    UPDATE INTERACTION
          │
          ▼
     PERSON TIMELINE
```

## 17. UI and UX Principles

- Clean and modern mobile interface.
- Simple navigation.
- Minimal unnecessary input fields.
- Clear distinction between memories, commitments, and conversations.
- AI extraction results should be editable and reviewable.
- Notifications should be actionable.
- People profiles should provide contextual information at a glance.
- Search should be easily accessible.
- Follow-up scheduling should be understandable and customizable.
- Use consistent design elements, icons, typography, and spacing.
- Ensure accessibility and readable text.
- Avoid overwhelming users with unnecessary AI-generated content.
- Prioritize user control over automatic changes.

## 18. MVP Development Priority

### Phase 1 — Essential Foundation

- Application navigation.
- Home dashboard.
- People management.
- Person profile.
- SQLite database.
- Search people.

### Phase 2 — Memory and Conversations

- Conversation note entry.
- Interaction history.
- Memory management.
- Person timeline.

### Phase 3 — Commitment Management

- Commitment creation.
- Commitment status.
- Due dates.
- Completion.
- Snooze and reschedule.

### Phase 4 — Reminders and Follow-Ups

- Follow-up frequency.
- Availability preferences.
- Scheduling logic.
- Local notifications.
- Important dates.

### Phase 5 — AI Integration

- Flask backend.
- AI API integration.
- Natural-language analysis.
- Memory extraction.
- Promise extraction.
- Date extraction.
- Structured JSON response.
- Validation.
- User confirmation.
- Save approved information.

### Phase 6 — Advanced Features

- Natural-language search.
- AI assistant.
- Conversation summarization.
- Personalized follow-up suggestions.
- Voice-to-text.
- Optional cloud backup.
- Advanced privacy controls.

The initial minimum viable product should prioritize People Management, Conversation Memory, Commitment Tracking, Follow-Up Scheduling, Notifications, and user-confirmed AI extraction. Advanced AI functionality can be introduced incrementally after the core application is stable.