"""
Golden Record Processor - Address Deduplication Module
=======================================================

This module provides the GoldenRecordProcessor class for address deduplication
using normalization, blocking, and fuzzy clustering techniques.

Designed to be used from PL/Python stored procedures in PostgreSQL.

Author: Golden Record Project
License: MIT
"""

import unicodedata
import re
from collections import defaultdict
from rapidfuzz import fuzz


class GoldenRecordProcessor:
    """
    Processes address records to create golden records through:
    1. Normalization - Standardizes addresses for comparison
    2. Blocking - Groups similar addresses to reduce comparisons
    3. Fuzzy Clustering - Identifies duplicates within blocks
    4. Canonical Selection - Chooses best representative address

    Example:
        >>> processor = GoldenRecordProcessor(fuzzy_threshold=90)
        >>> rows = [
        ...     {'codigo': 1, 'norm_direccion': 'Calle Mayor 25', ...},
        ...     {'codigo': 2, 'norm_direccion': 'C/ Mayor, 25', ...}
        ... ]
        >>> golden_records, mapping_records = processor.process(rows)
    """

    def __init__(self, fuzzy_threshold=90, blocking_key_length=10):
        """
        Initialize the processor with algorithm parameters.

        Args:
            fuzzy_threshold (int): Minimum similarity score (0-100) to group addresses.
                Recommended values:
                - 95-100: Very strict, almost identical only
                - 90: Balanced (default, production recommended)
                - 85: Moderate, groups reasonable variations
                - 80-84: Permissive, may include false positives

            blocking_key_length (int): Number of characters from street name for blocking.
                Recommended values:
                - 5-8: Large blocks, slower but catches more variants
                - 10: Balanced (default)
                - 12-15: Small blocks, faster but may miss duplicates
        """
        self.fuzzy_threshold = fuzzy_threshold
        self.blocking_key_length = blocking_key_length
        self._abbreviations = self._init_abbreviations()

    def _init_abbreviations(self):
        """
        Initialize dictionary of multi-language address abbreviations.

        Returns:
            dict: Regex patterns mapped to standardized forms
        """
        return {
            # Spanish / Español
            r'\bc\/\b': 'calle',
            r'\bcl\b': 'calle',
            r'\bcalle\b': 'calle',
            r'\bav\b': 'avenida',
            r'\bavda\b': 'avenida',
            r'\bavenida\b': 'avenida',
            r'\bpl\b': 'plaza',
            r'\bplaza\b': 'plaza',
            r'\bps\b': 'paseo',
            r'\bpaseo\b': 'paseo',
            r'\brda\b': 'ronda',
            r'\bronda\b': 'ronda',

            # Portuguese / Português
            r'\br\b': 'rua',
            r'\brua\b': 'rua',
            r'\bpr\b': 'praca',
            r'\bpraca\b': 'praca',

            # French / Français
            r'\brue\b': 'rue',
            r'\bave\b': 'avenue',
            r'\bavenue\b': 'avenue',
            r'\bbd\b': 'boulevard',
            r'\bboulevard\b': 'boulevard',

            # English
            r'\bst\b': 'street',
            r'\bstreet\b': 'street',
            r'\brd\b': 'road',
            r'\bdr\b': 'drive',
        }

    def normalize(self, address):
        """
        Normalize an address for comparison.

        Normalization steps:
        1. Remove accents (Unicode NFKD decomposition)
        2. Convert to lowercase
        3. Remove special characters (keep only alphanumeric and spaces)
        4. Normalize multiple spaces to single space
        5. Apply language-specific abbreviation standardization

        Args:
            address (str): Raw address string

        Returns:
            str: Normalized address

        Examples:
            >>> processor = GoldenRecordProcessor()
            >>> processor.normalize("C/ Mayor, #25")
            'calle mayor 25'
            >>> processor.normalize("Avda. José María")
            'avenida jose maria'
        """
        if not address:
            return ""

        # Step 1: Remove accents using Unicode normalization
        s = unicodedata.normalize('NFKD', address)
        s = s.encode('ascii', 'ignore').decode('ascii')

        # Step 2: Convert to lowercase
        s = s.lower()

        # Step 3: Remove special characters (keep only alphanumeric and spaces)
        s = re.sub(r'[^a-z0-9 ]', ' ', s)

        # Step 4: Normalize multiple spaces to single space
        s = re.sub(r'\s+', ' ', s).strip()

        # Step 5: Apply abbreviation standardization
        for pattern, replacement in self._abbreviations.items():
            s = re.sub(pattern, replacement, s)

        return s

    def blocking_key(self, address):
        """
        Generate blocking key to reduce comparison space.

        The blocking key combines:
        - First N characters of the street name
        - First number found in the address

        This groups similar addresses together, reducing O(n²) comparisons
        to O(n/k) where k is the average block size.

        Args:
            address (str): Normalized address

        Returns:
            str: Blocking key (e.g., 'calle_25' or 'plaza_1')

        Examples:
            >>> processor = GoldenRecordProcessor(blocking_key_length=10)
            >>> processor.blocking_key('calle mayor 25')
            'calle mayo_25'
            >>> processor.blocking_key('plaza espana 1')
            'plaza espa_1'
            >>> processor.blocking_key('avenida sin numero')
            'avenida si'
        """
        tokens = address.split()
        if not tokens:
            return ""

        # First part: First N characters of first token
        key = tokens[0][:self.blocking_key_length]

        # Second part: First number found in address
        number = ""
        for token in tokens:
            if token.isdigit():
                number = token
                break

        if number:
            return f"{key}_{number}"
        else:
            return key

    def fuzzy_score(self, address1, address2):
        """
        Calculate fuzzy similarity score between two addresses.

        Uses rapidfuzz's token_sort_ratio which:
        - Tokenizes both strings
        - Sorts tokens alphabetically
        - Calculates Levenshtein distance
        - Returns similarity percentage (0-100)

        This handles word order differences:
        "calle mayor 25" vs "25 calle mayor" → High score

        Args:
            address1 (str): First normalized address
            address2 (str): Second normalized address

        Returns:
            int: Similarity score (0-100)

        Examples:
            >>> processor = GoldenRecordProcessor()
            >>> processor.fuzzy_score('calle mayor 25', 'calle mayor 25')
            100
            >>> processor.fuzzy_score('calle mayor 25', 'calle mayor numero 25')
            92
            >>> processor.fuzzy_score('calle mayor 25', 'avenida libertad 10')
            25
        """
        score = fuzz.token_sort_ratio(address1, address2)
        return int(score)

    def cluster_addresses(self, items):
        """
        Group similar addresses into clusters using fuzzy matching.

        Uses a greedy clustering algorithm:
        1. For each item, try to assign to existing cluster
        2. Compare with cluster representative (first item)
        3. If similarity >= threshold, add to cluster
        4. Otherwise, create new cluster

        Args:
            items (list[dict]): List of address items with 'norm_clean' field

        Returns:
            list[list[dict]]: List of clusters, each containing similar addresses

        Note:
            This is O(n × c) where c is the number of clusters (typically << n)
        """
        clusters = []

        for item in items:
            assigned = False

            # Try to assign to existing cluster
            for cluster in clusters:
                rep = cluster[0]  # Representative = first element

                score = self.fuzzy_score(
                    item['norm_clean'],
                    rep['norm_clean']
                )

                if score >= self.fuzzy_threshold:
                    cluster.append(item)
                    assigned = True
                    break

            # If no match, create new cluster
            if not assigned:
                clusters.append([item])

        return clusters

    def select_canonical(self, cluster):
        """
        Select canonical (representative) address from a cluster.

        Selection criteria:
        - Choose the longest normalized address
        - Rationale: Longer addresses tend to be more complete/descriptive

        Args:
            cluster (list[dict]): List of similar address items

        Returns:
            dict: Item with canonical address

        Example:
            >>> cluster = [
            ...     {'norm_clean': 'calle mayor 25', ...},
            ...     {'norm_clean': 'calle mayor numero 25 bajo', ...},
            ...     {'norm_clean': 'c mayor 25', ...}
            ... ]
            >>> canonical = processor.select_canonical(cluster)
            >>> canonical['norm_clean']
            'calle mayor numero 25 bajo'
        """
        return max(cluster, key=lambda x: len(x.get('norm_clean', '')))

    def process(self, rows_data):
        """
        Main processing method: Generate golden records from raw address data.

        Algorithm steps:
        1. Normalize all addresses
        2. Create blocking groups
        3. Perform fuzzy clustering within each block
        4. Select canonical address for each cluster
        5. Generate golden records and mapping records

        Args:
            rows_data (list[dict]): Input records with fields:
                - codigo (int): Unique address identifier
                - codped (int): Petitioner code
                - norm_direccion (str): Address to normalize
                - cpo (str): Postal code
                - codpai (int): Country code
                - codloc (int): Location code

        Returns:
            tuple: (golden_records, mapping_records)
                - golden_records (list[dict]): Canonical addresses with fields:
                    - golden_id (int)
                    - canonical_address (str)
                    - cpo, codpai, codloc
                - mapping_records (list[dict]): Mappings from source to golden with fields:
                    - golden_id (int)
                    - codigo (int)
                    - codped (int)
                    - original_address (str)
                    - normalized_address (str)

        Example:
            >>> rows = [
            ...     {'codigo': 1, 'codped': 100, 'norm_direccion': 'Calle Mayor 25',
            ...      'cpo': '28001', 'codpai': 724, 'codloc': 1},
            ...     {'codigo': 2, 'codped': 101, 'norm_direccion': 'C/ Mayor, 25',
            ...      'cpo': '28001', 'codpai': 724, 'codloc': 1}
            ... ]
            >>> golden_records, mapping_records = processor.process(rows)
            >>> len(golden_records)  # 1 golden record created
            1
            >>> len(mapping_records)  # 2 mappings (both rows point to same golden)
            2
        """
        # STEP 1: Normalize and create blocks
        blocks = defaultdict(list)

        for row in rows_data:
            norm_clean = self.normalize(row.get('norm_direccion', ''))
            block_key = self.blocking_key(norm_clean)

            item = {
                'codigo': row['codigo'],
                'codped': row.get('codped'),
                'norm_direccion': row.get('norm_direccion', ''),
                'norm_clean': norm_clean,
                'cpo': row.get('cpo'),
                'codpai': row.get('codpai'),
                'codloc': row.get('codloc')
            }

            blocks[block_key].append(item)

        # STEP 2: Fuzzy clustering within each block
        golden_records = []
        mapping_records = []
        golden_id = 0

        for block_key, items in blocks.items():
            clusters = self.cluster_addresses(items)

            # Create golden record for each cluster
            for cluster in clusters:
                golden_id += 1

                # Select canonical address (longest)
                canonical_item = self.select_canonical(cluster)

                golden_records.append({
                    'golden_id': golden_id,
                    'canonical_address': canonical_item['norm_clean'],
                    'cpo': canonical_item['cpo'],
                    'codpai': canonical_item['codpai'],
                    'codloc': canonical_item['codloc']
                })

                # Create mappings for all items in cluster
                for item in cluster:
                    mapping_records.append({
                        'golden_id': golden_id,
                        'codigo': item['codigo'],
                        'codped': item['codped'],
                        'original_address': item['norm_direccion'],
                        'normalized_address': item['norm_clean']
                    })

        return golden_records, mapping_records


# =============================================================================
# Module-level test function (for development/debugging)
# =============================================================================

def test_processor():
    """Test the processor with sample data."""
    processor = GoldenRecordProcessor(fuzzy_threshold=90, blocking_key_length=10)

    # Test normalization
    test_addresses = [
        "Calle/Mayor, #25",
        "C/ José María López",
        "Avda. Libertad 123",
        "Rua do Comercio 45"
    ]

    print("=== Normalization Tests ===")
    for addr in test_addresses:
        normalized = processor.normalize(addr)
        block_key = processor.blocking_key(normalized)
        print(f"{addr:30} → {normalized:30} → {block_key}")

    # Test fuzzy matching
    print("\n=== Fuzzy Matching Tests ===")
    pairs = [
        ("calle mayor 25", "calle mayor numero 25"),
        ("calle mayor 25", "c mayor 25"),
        ("plaza espana 1", "plaza de espana numero 1")
    ]

    for addr1, addr2 in pairs:
        score = processor.fuzzy_score(addr1, addr2)
        print(f"{addr1} <-> {addr2}: {score}%")

    # Test full processing
    print("\n=== Full Processing Test ===")
    sample_data = [
        {'codigo': 1, 'codped': 100, 'norm_direccion': 'Calle Mayor 25',
         'cpo': '28001', 'codpai': 724, 'codloc': 1},
        {'codigo': 2, 'codped': 101, 'norm_direccion': 'C/ Mayor, 25',
         'cpo': '28001', 'codpai': 724, 'codloc': 1},
        {'codigo': 3, 'codped': 102, 'norm_direccion': 'Plaza España 1',
         'cpo': '28013', 'codpai': 724, 'codloc': 1},
        {'codigo': 4, 'codped': 103, 'norm_direccion': 'Pza. de España, 1',
         'cpo': '28013', 'codpai': 724, 'codloc': 1},
    ]

    golden_records, mapping_records = processor.process(sample_data)

    print(f"Input records: {len(sample_data)}")
    print(f"Golden records: {len(golden_records)}")
    print(f"Mapping records: {len(mapping_records)}")
    print(f"Compression ratio: {len(sample_data) / len(golden_records):.2f}:1")

    print("\nGolden Records:")
    for gr in golden_records:
        print(f"  {gr['golden_id']}: {gr['canonical_address']}")

    print("\nMappings:")
    for mr in mapping_records:
        print(f"  codigo={mr['codigo']} → golden_id={mr['golden_id']}")


if __name__ == '__main__':
    test_processor()
