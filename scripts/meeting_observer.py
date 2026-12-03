"""Apply public meeting transport edits for tests/benchmarks, without reading policy.

Rust owns recognition, attribution, echo selection and paragraph construction.
This observer only applies its versioned records and array edits.
"""


class MeetingObserver:
    def __init__(self, *, include_timeline=False):
        self.include_timeline = include_timeline
        self.sequence = -1
        self.revision = 0
        self.segments = []
        self.paragraphs = []
        self.records = {}

    @staticmethod
    def splice(previous, edit):
        start, count = edit['start'], edit['delete']
        if not (0 <= start <= len(previous) and 0 <= count <= len(previous) - start):
            raise ValueError('invalid meeting reading edit')
        return [*previous[:start], *edit['insert'], *previous[start + count:]]

    def consume(self, event):
        # Test helpers can pass their already-observed prefix to finish().
        if event['sequence'] <= self.sequence:
            return event
        self.sequence = event['sequence']
        if event['type'] != 'update' or not event['data'].get('reading_changes'):
            return event
        data = event['data']
        changes, records = data['reading_changes'], data['timeline_changes']
        if (changes['version'] != 1 or records['version'] != 1
                or changes['base_revision'] != self.revision
                or records['base_revision'] != self.revision
                or changes['revision'] != records['revision']):
            raise ValueError('out-of-order canonical meeting edits')
        segments = self.splice(self.segments, changes['segments'])
        paragraphs = self.splice(self.paragraphs, changes['paragraphs'])
        conversation = dict(text='\n\n'.join(p['text'] for p in paragraphs), segments=segments, paragraphs=paragraphs)
        if data.get('conversation') is not None and data['conversation'] != conversation:
            raise ValueError('reading edits disagree with the Rust reference')
        self.segments, self.paragraphs, self.revision = segments, paragraphs, changes['revision']
        result = dict(event, data=dict(data, conversation=conversation))
        if self.include_timeline:
            for identity in records['remove']:
                del self.records[identity]
            for record in records['upsert']:
                self.records[record['id']] = record
            result['data']['timeline'] = dict(version=1, sample_rate=16000, revision=self.revision,
                clean_output=records['clean_output'], source_frames=records['source_frames'],
                records=sorted(self.records.values(), key=lambda r: (r['core_start_frame'], r['source_id'] == 'system')))
        return result
